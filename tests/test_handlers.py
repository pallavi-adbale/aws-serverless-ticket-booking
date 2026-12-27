import importlib.util
import json
import os
import unittest
from decimal import Decimal
from unittest.mock import MagicMock, patch

from botocore.exceptions import ClientError

# Set required env vars before importing Lambda handlers
os.environ.setdefault("EVENTS_TABLE", "test-events")
os.environ.setdefault("BOOKINGS_TABLE", "test-bookings")
os.environ.setdefault("EVENT_BUS_NAME", "test-booking-bus")
os.environ.setdefault("RECEIPTS_BUCKET", "test-receipts-bucket")
os.environ.setdefault("SNS_TOPIC_ARN", "arn:aws:sns:us-east-2:123456789012:test-topic")
os.environ.setdefault("AWS_DEFAULT_REGION", "us-east-2")

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _load_module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


booking_api = _load_module("booking_api_handler", os.path.join(ROOT, "lambdas", "booking_api", "handler.py"))
ticket_worker = _load_module("ticket_worker_handler", os.path.join(ROOT, "lambdas", "ticket_worker", "handler.py"))


class TestBookingApi(unittest.TestCase):
    def test_health_endpoint(self):
        event = {"requestContext": {"http": {"method": "GET"}}, "rawPath": "/health"}
        res = booking_api.lambda_handler(event, None)
        self.assertEqual(res["statusCode"], 200)
        body = json.loads(res["body"])
        self.assertEqual(body["status"], "ok")

    def test_web_ui_endpoint(self):
        event = {"requestContext": {"http": {"method": "GET"}}, "rawPath": "/"}
        res = booking_api.lambda_handler(event, None)
        self.assertEqual(res["statusCode"], 200)
        self.assertIn("text/html", res["headers"]["Content-Type"])
        self.assertIn("escapeHtml", res["body"])
        self.assertEqual(res["headers"]["X-Content-Type-Options"], "nosniff")

    @patch.object(booking_api, "ensure_seed_events")
    def test_create_booking_validation(self, _mock_seed):
        event = {
            "requestContext": {"http": {"method": "POST"}},
            "rawPath": "/bookings",
            "body": json.dumps({"event_id": "bus-pune-mumbai", "user_email": "bad-email", "quantity": 1}),
        }
        res = booking_api.lambda_handler(event, None)
        self.assertEqual(res["statusCode"], 400)

    @patch.object(booking_api, "ensure_seed_events")
    def test_create_booking_quantity_bounds(self, _mock_seed):
        event = {
            "requestContext": {"http": {"method": "POST"}},
            "rawPath": "/bookings",
            "body": json.dumps({"event_id": "bus-pune-mumbai", "user_email": "user@example.com", "quantity": 11}),
        }
        res = booking_api.lambda_handler(event, None)
        self.assertEqual(res["statusCode"], 400)

    @patch.object(booking_api, "ensure_seed_events")
    def test_create_booking_insufficient_seats_returns_409(self, _mock_seed):
        mock_events = MagicMock()
        mock_events.get_item.return_value = {
            "Item": {"event_id": "bus-pune-mumbai", "title": "Pune → Mumbai (Shivneri AC Volvo · 06:30 AM)", "price": Decimal("49")}
        }
        mock_ddb = MagicMock()
        mock_ddb.transact_write_items.side_effect = ClientError(
            {"Error": {"Code": "TransactionCanceledException", "Message": "Conditional check failed"}},
            "TransactWriteItems",
        )
        with (
            patch.object(booking_api, "events_table", mock_events),
            patch.object(booking_api, "ddb_client", mock_ddb),
        ):
            event = {
                "requestContext": {"http": {"method": "POST"}},
                "rawPath": "/bookings",
                "body": json.dumps({"event_id": "bus-pune-mumbai", "user_email": "user@example.com", "quantity": 5}),
            }
            res = booking_api.lambda_handler(event, None)
        self.assertEqual(res["statusCode"], 409)

    @patch.object(booking_api, "ensure_seed_events")
    def test_create_booking_idempotent_replay(self, _mock_seed):
        mock_bookings = MagicMock()
        mock_bookings.get_item.return_value = {
            "Item": {"booking_id": "BKG-EXISTING", "status": "CONFIRMED", "quantity": Decimal("2")}
        }
        with patch.object(booking_api, "bookings_table", mock_bookings):
            event = {
                "requestContext": {"http": {"method": "POST"}},
                "rawPath": "/bookings",
                "headers": {"Idempotency-Key": "req-123"},
                "body": json.dumps({"event_id": "bus-pune-mumbai", "user_email": "user@example.com", "quantity": 2}),
            }
            res = booking_api.lambda_handler(event, None)
        self.assertEqual(res["statusCode"], 200)
        self.assertTrue(json.loads(res["body"])["idempotent_replay"])

    def test_cancel_missing_booking_returns_404(self):
        mock_bookings = MagicMock()
        mock_bookings.get_item.return_value = {}
        with patch.object(booking_api, "bookings_table", mock_bookings):
            event = {"requestContext": {"http": {"method": "DELETE"}}, "rawPath": "/bookings/BKG-MISSING"}
            res = booking_api.lambda_handler(event, None)
        self.assertEqual(res["statusCode"], 404)

    @patch.object(booking_api, "ensure_seed_events")
    def test_create_booking_publishes_eventbridge_event(self, _mock_seed):
        mock_events_table = MagicMock()
        mock_events_table.get_item.return_value = {
            "Item": {"event_id": "bus-pune-mumbai", "title": "Pune → Mumbai (Shivneri AC Volvo · 06:30 AM)", "price": Decimal("49")}
        }
        mock_ddb = MagicMock()
        mock_eb = MagicMock()
        mock_eb.put_events.return_value = {"FailedEntryCount": 0, "Entries": [{"EventId": "evt-1"}]}
        with (
            patch.object(booking_api, "events_table", mock_events_table),
            patch.object(booking_api, "ddb_client", mock_ddb),
            patch.object(booking_api, "events_client", mock_eb),
        ):
            event = {
                "requestContext": {"http": {"method": "POST"}},
                "rawPath": "/bookings",
                "body": json.dumps({"event_id": "bus-pune-mumbai", "user_email": "user@example.com", "quantity": 2}),
            }
            res = booking_api.lambda_handler(event, None)
        self.assertEqual(res["statusCode"], 201)
        entry = mock_eb.put_events.call_args.kwargs["Entries"][0]
        self.assertEqual(entry["EventBusName"], "test-booking-bus")
        self.assertEqual(entry["DetailType"], "BookingCreated")
        self.assertEqual(entry["Source"], "ticket-booking.api")

    def test_cancel_booking_publishes_eventbridge_event(self):
        mock_bookings = MagicMock()
        mock_bookings.get_item.return_value = {
            "Item": {
                "booking_id": "BKG-1234",
                "event_id": "bus-pune-mumbai",
                "event_title": "Summit",
                "user_email": "user@example.com",
                "quantity": Decimal("2"),
                "status": "CONFIRMED",
            }
        }
        mock_ddb = MagicMock()
        mock_eb = MagicMock()
        mock_eb.put_events.return_value = {"FailedEntryCount": 0, "Entries": [{"EventId": "evt-2"}]}
        with (
            patch.object(booking_api, "bookings_table", mock_bookings),
            patch.object(booking_api, "ddb_client", mock_ddb),
            patch.object(booking_api, "events_client", mock_eb),
        ):
            event = {"requestContext": {"http": {"method": "DELETE"}}, "rawPath": "/bookings/BKG-1234"}
            res = booking_api.lambda_handler(event, None)
        self.assertEqual(res["statusCode"], 200)
        entry = mock_eb.put_events.call_args.kwargs["Entries"][0]
        self.assertEqual(entry["DetailType"], "BookingCancelled")


class TestTicketWorker(unittest.TestCase):
    def test_partial_batch_failure_reporting(self):
        bad_event = {"Records": [{"messageId": "msg-1", "body": "{invalid-json"}]}
        with patch.object(ticket_worker, "s3", MagicMock()):
            res = ticket_worker.lambda_handler(bad_event, None)
        self.assertEqual(res, {"batchItemFailures": [{"itemIdentifier": "msg-1"}]})

    def test_process_record_happy_path(self):
        mock_s3 = MagicMock()
        mock_ddb = MagicMock()
        mock_sns = MagicMock()
        payload = {
            "booking_id": "BKG-12345678",
            "event_id": "bus-pune-mumbai",
            "event_title": "Pune → Mumbai (Shivneri AC Volvo · 06:30 AM)",
            "user_email": "user@example.com",
            "quantity": 2,
            "total_amount": 98,
        }
        event = {"Records": [{"messageId": "msg-ok", "body": json.dumps(payload)}]}
        with (
            patch.object(ticket_worker, "s3", mock_s3),
            patch.object(ticket_worker, "bookings_table", mock_ddb),
            patch.object(ticket_worker, "sns", mock_sns),
        ):
            res = ticket_worker.lambda_handler(event, None)

        self.assertEqual(res, {"batchItemFailures": []})
        mock_s3.put_object.assert_called_once()
        self.assertEqual(mock_s3.put_object.call_args.kwargs["ServerSideEncryption"], "AES256")
        mock_ddb.update_item.assert_called_once()
        mock_sns.publish.assert_called_once()

    def test_process_record_skips_sns_when_not_pending(self):
        mock_s3 = MagicMock()
        mock_ddb = MagicMock()
        mock_ddb.update_item.side_effect = ClientError(
            {"Error": {"Code": "ConditionalCheckFailedException", "Message": "already processed"}},
            "UpdateItem",
        )
        mock_sns = MagicMock()
        payload = {
            "booking_id": "BKG-12345678",
            "event_id": "bus-pune-mumbai",
            "event_title": "Pune → Mumbai (Shivneri AC Volvo · 06:30 AM)",
            "user_email": "user@example.com",
            "quantity": 2,
            "total_amount": 98,
        }
        event = {"Records": [{"messageId": "msg-dup", "body": json.dumps(payload)}]}
        with (
            patch.object(ticket_worker, "s3", mock_s3),
            patch.object(ticket_worker, "bookings_table", mock_ddb),
            patch.object(ticket_worker, "sns", mock_sns),
        ):
            res = ticket_worker.lambda_handler(event, None)

        self.assertEqual(res, {"batchItemFailures": []})
        mock_sns.publish.assert_not_called()


if __name__ == "__main__":
    unittest.main()

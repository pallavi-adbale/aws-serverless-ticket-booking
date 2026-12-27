import json
import os
from datetime import datetime, timezone

import boto3
from botocore.exceptions import ClientError

dynamodb = boto3.resource("dynamodb")
s3 = boto3.client("s3")
sns = boto3.client("sns")

BOOKINGS_TABLE = os.environ["BOOKINGS_TABLE"]
RECEIPTS_BUCKET = os.environ["RECEIPTS_BUCKET"]
SNS_TOPIC_ARN = os.environ["SNS_TOPIC_ARN"]

bookings_table = dynamodb.Table(BOOKINGS_TABLE)


REQUIRED_FIELDS = ("booking_id", "event_id", "event_title", "user_email", "quantity", "total_amount")


def log_event(level, action, **fields):
    record = {
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "level": level,
        "service": "ticket-worker",
        "action": action,
        **fields,
    }
    print(json.dumps(record, default=str))


def process_record(record):
    payload = json.loads(record["body"])
    missing = [field for field in REQUIRED_FIELDS if field not in payload]
    if missing:
        raise ValueError(f"Missing required booking fields: {missing}")

    booking_id = payload["booking_id"]
    now_iso = datetime.now(timezone.utc).isoformat()
    receipt_key = f"receipts/{booking_id}.json"

    receipt_doc = {
        "booking_id": booking_id,
        "event_id": payload["event_id"],
        "event_title": payload["event_title"],
        "user_email": payload["user_email"],
        "quantity": payload["quantity"],
        "total_amount_inr": payload["total_amount"],
        "status": "CONFIRMED",
        "issued_at": now_iso,
    }

    # 1. Archive immutable JSON ticket receipt to encrypted S3 bucket
    s3.put_object(
        Bucket=RECEIPTS_BUCKET,
        Key=receipt_key,
        Body=json.dumps(receipt_doc, indent=2).encode("utf-8"),
        ContentType="application/json",
        ServerSideEncryption="AES256",
    )

    # 2. Mark booking CONFIRMED only if it was not cancelled while queued
    try:
        bookings_table.update_item(
            Key={"booking_id": booking_id},
            UpdateExpression="SET #s = :confirmed, receipt_s3_key = :rk, confirmed_at = :ts",
            ConditionExpression="#s = :pending",
            ExpressionAttributeNames={"#s": "status"},
            ExpressionAttributeValues={
                ":confirmed": "CONFIRMED",
                ":pending": "PENDING",
                ":rk": receipt_key,
                ":ts": now_iso,
            },
        )
    except ClientError as exc:
        if exc.response["Error"]["Code"] == "ConditionalCheckFailedException":
            log_event("INFO", "confirmation_skipped", booking_id=booking_id, reason="not_pending")
            return
        raise

    # 3. Publish confirmation notification to SNS
    sns.publish(
        TopicArn=SNS_TOPIC_ARN,
        Subject=f"Bus Ticket Confirmed: {payload['event_title']} ({booking_id})",
        Message=(
            f"Your bus ticket booking is confirmed!\n\n"
            f"Booking ID : {booking_id}\n"
            f"Bus Route  : {payload['event_title']}\n"
            f"Passenger  : {payload['user_email']}\n"
            f"Seats      : {payload['quantity']}\n"
            f"Total Paid : ₹{payload['total_amount']}\n"
            f"Receipt S3 : s3://{RECEIPTS_BUCKET}/{receipt_key}\n"
            f"Confirmed  : {now_iso}\n"
        ),
    )


    log_event("INFO", "booking_confirmed", booking_id=booking_id, receipt_s3_key=receipt_key)


def lambda_handler(event, context):
    batch_item_failures = []
    for record in event.get("Records", []):
        try:
            process_record(record)
        except Exception as exc:
            log_event(
                "ERROR",
                "record_processing_failed",
                message_id=record.get("messageId"),
                error=str(exc),
            )
            batch_item_failures.append({"itemIdentifier": record["messageId"]})

    return {"batchItemFailures": batch_item_failures}

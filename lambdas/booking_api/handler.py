import hashlib
import json
import os
import re
import uuid
from datetime import datetime, timezone
from decimal import Decimal

import boto3
from boto3.dynamodb.conditions import Key
from botocore.exceptions import ClientError

dynamodb = boto3.resource("dynamodb")
ddb_client = boto3.client("dynamodb")
events_client = boto3.client("events")

EVENTS_TABLE = os.environ["EVENTS_TABLE"]
BOOKINGS_TABLE = os.environ["BOOKINGS_TABLE"]
EVENT_BUS_NAME = os.environ["EVENT_BUS_NAME"]
EVENT_SOURCE = "ticket-booking.api"
AWS_REGION = os.environ.get("APP_REGION") or os.environ.get("AWS_REGION", "us-east-2")
EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
CANCELLED_TTL_SECONDS = 90 * 24 * 60 * 60


def log_event(level, action, **fields):
    record = {
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "level": level,
        "service": "booking-api",
        "action": action,
        **fields,
    }
    print(json.dumps(record, default=str))

events_table = dynamodb.Table(EVENTS_TABLE)
bookings_table = dynamodb.Table(BOOKINGS_TABLE)

SEED_EVENTS = [
    {
        "event_id": "bus-pune-mumbai",
        "title": "Pune → Mumbai (Shivneri AC Volvo · 06:30 AM)",
        "venue": "Swargate Bus Stand, Pune",
        "date": "2027-01-18",
        "price": Decimal("550"),
        "total_seats": 40,
        "available_seats": 40,
    },
    {
        "event_id": "bus-pune-goa",
        "title": "Pune → Goa (Purple AC Sleeper · 09:00 PM)",
        "venue": "Wakad Highway Stop, Pune",
        "date": "2027-01-20",
        "price": Decimal("1250"),
        "total_seats": 32,
        "available_seats": 32,
    },
    {
        "event_id": "bus-pune-bengaluru",
        "title": "Pune → Bengaluru (VRL Multi-Axle Sleeper · 07:30 PM)",
        "venue": "Katraj Bus Stand, Pune",
        "date": "2027-01-22",
        "price": Decimal("1499"),
        "total_seats": 36,
        "available_seats": 36,
    },
]

HTML_PAGE = """<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Serverless Bus Ticket Booking Platform</title>
  <style>
    :root { --bg: #0f172a; --card: #1e293b; --border: #334155; --accent: #38bdf8; --ok: #22c55e; --warn: #f59e0b; --err: #ef4444; --text: #f8fafc; --muted: #94a3b8; }
    * { box-sizing: border-box; }
    body { margin: 0; font-family: system-ui, -apple-system, sans-serif; background: var(--bg); color: var(--text); line-height: 1.5; }
    .wrap { max-width: 980px; margin: 0 auto; padding: 2rem 1rem 4rem; }
    header { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 1rem; margin-bottom: 2rem; border-bottom: 1px solid var(--border); padding-bottom: 1rem; }
    h1 { margin: 0; font-size: 1.6rem; }
    .badge { font-size: 0.78rem; padding: 0.25rem 0.6rem; border-radius: 999px; background: rgba(56,189,248,0.15); color: var(--accent); border: 1px solid rgba(56,189,248,0.35); }
    .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(270px, 1fr)); gap: 1rem; margin-bottom: 2rem; }
    .card { background: var(--card); border: 1px solid var(--border); border-radius: 10px; padding: 1.2rem; }
    .card h3 { margin: 0 0 0.4rem; font-size: 1.1rem; }
    .meta { color: var(--muted); font-size: 0.9rem; margin-bottom: 0.9rem; }
    .seats { font-weight: 600; color: var(--accent); margin-bottom: 0.9rem; }
    label { display: block; font-size: 0.82rem; color: var(--muted); margin-bottom: 0.25rem; }
    input, select, button { width: 100%; padding: 0.55rem 0.7rem; border-radius: 6px; border: 1px solid var(--border); background: #0f172a; color: var(--text); margin-bottom: 0.75rem; font-size: 0.92rem; }
    button { background: var(--accent); color: #0f172a; font-weight: 700; cursor: pointer; border: none; }
    button:hover { opacity: 0.92; }
    button.cancel { background: transparent; color: var(--err); border: 1px solid var(--err); width: auto; padding: 0.3rem 0.65rem; margin: 0; font-size: 0.8rem; }
    table { width: 100%; border-collapse: collapse; font-size: 0.88rem; }
    th, td { text-align: left; padding: 0.6rem 0.5rem; border-bottom: 1px solid var(--border); }
    th { color: var(--muted); font-weight: 600; }
    .status-CONFIRMED { color: var(--ok); font-weight: 700; }
    .status-PENDING { color: var(--warn); font-weight: 700; }
    .status-CANCELLED { color: var(--err); font-weight: 700; }
    #msg { padding: 0.75rem 1rem; border-radius: 8px; margin-bottom: 1rem; display: none; }
    #msg.ok { display: block; background: rgba(34,197,94,0.15); border: 1px solid var(--ok); }
    #msg.err { display: block; background: rgba(239,68,68,0.15); border: 1px solid var(--err); }
  </style>
</head>
<body>
  <div class="wrap">
    <header>
      <div>
        <h1>Serverless Bus Ticket Booking</h1>
        <div class="meta" style="margin:0;">API Gateway + Lambda + DynamoDB (Atomic) + EventBridge + SQS + S3 Receipts + SNS Email Alerts</div>
      </div>
      <span class="badge">AWS Serverless · __AWS_REGION__</span>
    </header>

    <div id="msg"></div>

    <h2>Available Buses</h2>
    <div id="events" class="grid">Loading buses...</div>

    <div class="card">
      <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:0.75rem;">
        <h2 style="margin:0;font-size:1.2rem;">Recent Bookings</h2>
        <button onclick="loadData()" style="width:auto;margin:0;padding:0.4rem 0.85rem;">Refresh</button>
      </div>
      <div style="overflow-x:auto;">
        <table>
          <thead><tr><th>Booking ID</th><th>Bus Route</th><th>Passenger Email</th><th>Seats</th><th>Total</th><th>Status</th><th>Receipt</th><th>Action</th></tr></thead>
          <tbody id="bookings"><tr><td colspan="8">Loading...</td></tr></tbody>
        </table>
      </div>
    </div>
  </div>

  <script>
    function escapeHtml(value) {
      return String(value ?? "").replace(/[&<>"']/g, ch => ({
        "&": "&amp;",
        "<": "&lt;",
        ">": "&gt;",
        '"': "&quot;",
        "'": "&#39;",
      }[ch]));
    }

    function showMsg(text, isErr) {
      const el = document.getElementById("msg");
      el.textContent = text;
      el.className = isErr ? "err" : "ok";
    }

    async function loadData() {
      const [evRes, bkRes] = await Promise.all([fetch("events"), fetch("bookings")]);
      const evData = await evRes.json();
      const bkData = await bkRes.json();

      document.getElementById("events").innerHTML = (evData.events || []).map(ev => {
        const id = escapeHtml(ev.event_id);
        return `
        <div class="card">
          <h3>${escapeHtml(ev.title)}</h3>
          <div class="meta">${escapeHtml(ev.venue)} · ${escapeHtml(ev.date)} · ₹${escapeHtml(ev.price)}/seat</div>
          <div class="seats">Available Seats: ${escapeHtml(ev.available_seats)} / ${escapeHtml(ev.total_seats)}</div>
          <label>Passenger Email</label>
          <input type="email" id="email-${id}" placeholder="passenger@example.com" required />
          <label>Seats (1-10)</label>
          <input type="number" id="qty-${id}" min="1" max="10" value="1" />
          <button data-book="${id}" ${ev.available_seats < 1 ? "disabled" : ""}>
            ${ev.available_seats < 1 ? "Bus Full" : "Book Seat"}
          </button>
        </div>
      `;
      }).join("");

      const rows = bkData.bookings || [];
      document.getElementById("bookings").innerHTML = rows.length ? rows.map(b => {
        const bid = escapeHtml(b.booking_id);
        const status = escapeHtml(b.status);
        return `
        <tr>
          <td><code>${bid}</code></td>
          <td>${escapeHtml(b.event_title)}</td>
          <td>${escapeHtml(b.user_email)}</td>
          <td>${escapeHtml(b.quantity)}</td>
          <td>₹${escapeHtml(b.total_amount)}</td>
          <td class="status-${status}">${status}</td>
          <td><code>${escapeHtml(b.receipt_s3_key || "queued...")}</code></td>
          <td>${b.status !== "CANCELLED" ? `<button class="cancel" data-cancel="${bid}">Cancel</button>` : "-"}</td>
        </tr>
      `;
      }).join("") : `<tr><td colspan="8">No bookings yet. Reserve a seat above!</td></tr>`;

      document.querySelectorAll("[data-book]").forEach(btn => {
        btn.addEventListener("click", () => book(btn.dataset.book));
      });
      document.querySelectorAll("[data-cancel]").forEach(btn => {
        btn.addEventListener("click", () => cancelBooking(btn.dataset.cancel));
      });
    }

    async function book(eventId) {
      const email = document.getElementById("email-" + eventId).value.trim();
      const qty = parseInt(document.getElementById("qty-" + eventId).value, 10);
      if (!email) { showMsg("Please enter your email address.", true); return; }
      const idempotencyKey = (crypto && crypto.randomUUID) ? crypto.randomUUID() : String(Date.now());
      const res = await fetch("bookings", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": idempotencyKey
        },
        body: JSON.stringify({ event_id: eventId, user_email: email, quantity: qty })
      });
      const data = await res.json();
      if (!res.ok) { showMsg(data.error || "Booking failed", true); return; }
      showMsg(`Booked ${data.booking.booking_id}! Published to EventBridge -> SQS (refresh in 2s for CONFIRMED & S3 receipt).`, false);
      setTimeout(loadData, 1500);
      loadData();
    }

    async function cancelBooking(bookingId) {
      const res = await fetch("bookings/" + encodeURIComponent(bookingId), { method: "DELETE" });
      const data = await res.json();
      if (!res.ok) { showMsg(data.error || "Cancel failed", true); return; }
      showMsg(`Bus booking ${bookingId} cancelled, seats restored, and cancellation email sent via SNS.`, false);
      loadData();
    }

    loadData();
  </script>
</body>
</html>
"""


class DecimalEncoder(json.JSONEncoder):
    def default(self, obj):
        if isinstance(obj, Decimal):
            return int(obj) if obj % 1 == 0 else float(obj)
        return super().default(obj)


def response(status_code, body, content_type="application/json"):
    if content_type == "application/json":
        payload = json.dumps(body, cls=DecimalEncoder)
    else:
        payload = body
    return {
        "statusCode": status_code,
        "headers": {
            "Content-Type": content_type,
            "Access-Control-Allow-Origin": "*",
            "Access-Control-Allow-Headers": "Content-Type,Idempotency-Key",
            "X-Content-Type-Options": "nosniff",
            "X-Frame-Options": "DENY",
            "Referrer-Policy": "no-referrer",
        },
        "body": payload,
    }


def ensure_seed_events():
    scan = events_table.scan(Limit=1)
    if scan.get("Items"):
        return
    for item in SEED_EVENTS:
        try:
            events_table.put_item(
                Item=item,
                ConditionExpression="attribute_not_exists(event_id)",
            )
        except ClientError as exc:
            if exc.response["Error"]["Code"] != "ConditionalCheckFailedException":
                raise


def list_events():
    ensure_seed_events()
    items = events_table.scan().get("Items", [])
    items.sort(key=lambda x: x["date"])
    return response(200, {"events": items})


def list_bookings(query_params):
    email = (query_params or {}).get("email")
    if email:
        res = bookings_table.query(
            IndexName="user_email-index",
            KeyConditionExpression=Key("user_email").eq(email),
        )
        items = res.get("Items", [])
    else:
        items = bookings_table.scan(Limit=25).get("Items", [])
    items.sort(key=lambda x: x.get("created_at", ""), reverse=True)
    return response(200, {"bookings": items})


def publish_domain_event(detail_type, detail):
    result = events_client.put_events(
        Entries=[
            {
                "EventBusName": EVENT_BUS_NAME,
                "Source": EVENT_SOURCE,
                "DetailType": detail_type,
                "Detail": json.dumps(detail, cls=DecimalEncoder),
            }
        ]
    )
    if result.get("FailedEntryCount", 0) > 0:
        raise RuntimeError(f"Failed publishing {detail_type} event to EventBridge: {result.get('Entries')}")


def _derive_booking_id(idempotency_key, event_id, user_email):
    if idempotency_key:
        digest = hashlib.sha256(f"{idempotency_key}:{event_id}:{user_email}".encode("utf-8")).hexdigest()
        return f"BKG-{digest[:12].upper()}"
    return f"BKG-{uuid.uuid4().hex[:8].upper()}"


def create_booking(body_str, headers=None, request_id=None):
    ensure_seed_events()
    try:
        data = json.loads(body_str or "{}")
    except json.JSONDecodeError:
        return response(400, {"error": "Invalid JSON payload"})

    event_id = (data.get("event_id") or "").strip()
    user_email = (data.get("user_email") or "").strip().lower()
    try:
        quantity = int(data.get("quantity", 1))
    except (TypeError, ValueError):
        return response(400, {"error": "quantity must be an integer"})

    if not event_id or not EMAIL_RE.match(user_email):
        return response(400, {"error": "Valid event_id and user_email are required"})
    if quantity < 1 or quantity > 10:
        return response(400, {"error": "quantity must be between 1 and 10"})

    norm_headers = {k.lower(): v for k, v in (headers or {}).items()}
    idempotency_key = (norm_headers.get("idempotency-key") or data.get("idempotency_key") or "").strip()
    booking_id = _derive_booking_id(idempotency_key, event_id, user_email)

    # Idempotency check before seat lookup/decrement
    if idempotency_key:
        existing = bookings_table.get_item(Key={"booking_id": booking_id}).get("Item")
        if existing:
            log_event("INFO", "booking_idempotent_replay", booking_id=booking_id, request_id=request_id)
            return response(200, {"message": "Booking already accepted", "booking": existing, "idempotent_replay": True})

    ev = events_table.get_item(Key={"event_id": event_id}).get("Item")
    if not ev:
        return response(404, {"error": f"Event '{event_id}' not found"})

    now_iso = datetime.now(timezone.utc).isoformat()
    total_amount = int(ev["price"]) * quantity

    # Atomic transaction: decrement seats only if available_seats >= quantity, and create booking
    try:
        ddb_client.transact_write_items(
            TransactItems=[
                {
                    "Update": {
                        "TableName": EVENTS_TABLE,
                        "Key": {"event_id": {"S": event_id}},
                        "UpdateExpression": "SET available_seats = available_seats - :q",
                        "ConditionExpression": "available_seats >= :q",
                        "ExpressionAttributeValues": {":q": {"N": str(quantity)}},
                    }
                },
                {
                    "Put": {
                        "TableName": BOOKINGS_TABLE,
                        "Item": {
                            "booking_id": {"S": booking_id},
                            "event_id": {"S": event_id},
                            "event_title": {"S": ev["title"]},
                            "user_email": {"S": user_email},
                            "quantity": {"N": str(quantity)},
                            "total_amount": {"N": str(total_amount)},
                            "status": {"S": "PENDING"},
                            "created_at": {"S": now_iso},
                        },
                        "ConditionExpression": "attribute_not_exists(booking_id)",
                    }
                },
            ]
        )
    except ClientError as exc:
        if exc.response["Error"]["Code"] == "TransactionCanceledException":
            log_event("WARN", "booking_conflict", event_id=event_id, booking_id=booking_id, request_id=request_id)
            return response(409, {"error": "Not enough available seats for this event"})
        raise

    booking_record = {
        "booking_id": booking_id,
        "event_id": event_id,
        "event_title": ev["title"],
        "user_email": user_email,
        "quantity": quantity,
        "total_amount": total_amount,
        "status": "PENDING",
        "created_at": now_iso,
    }

    # Publish domain event to EventBridge -> Rule routes BookingCreated to SQS worker queue
    publish_domain_event("BookingCreated", booking_record)

    log_event(
        "INFO",
        "booking_created",
        booking_id=booking_id,
        event_id=event_id,
        quantity=quantity,
        total_amount=total_amount,
        request_id=request_id,
    )
    return response(201, {"message": "Booking accepted", "booking": booking_record})


def cancel_booking(booking_id, request_id=None):
    booking = bookings_table.get_item(Key={"booking_id": booking_id}).get("Item")
    if not booking:
        return response(404, {"error": "Booking not found"})
    if booking["status"] == "CANCELLED":
        return response(409, {"error": "Booking is already cancelled"})

    qty = int(booking["quantity"])
    now = datetime.now(timezone.utc)
    now_iso = now.isoformat()
    expires_at = int(now.timestamp()) + CANCELLED_TTL_SECONDS

    try:
        ddb_client.transact_write_items(
            TransactItems=[
                {
                    "Update": {
                        "TableName": BOOKINGS_TABLE,
                        "Key": {"booking_id": {"S": booking_id}},
                        "UpdateExpression": "SET #s = :cancelled, cancelled_at = :ts, expires_at = :ttl",
                        "ConditionExpression": "#s <> :cancelled",
                        "ExpressionAttributeNames": {"#s": "status"},
                        "ExpressionAttributeValues": {
                            ":cancelled": {"S": "CANCELLED"},
                            ":ts": {"S": now_iso},
                            ":ttl": {"N": str(expires_at)},
                        },
                    }
                },
                {
                    "Update": {
                        "TableName": EVENTS_TABLE,
                        "Key": {"event_id": {"S": booking["event_id"]}},
                        "UpdateExpression": "SET available_seats = available_seats + :q",
                        "ExpressionAttributeValues": {":q": {"N": str(qty)}},
                    }
                },
            ]
        )
    except ClientError as exc:
        if exc.response["Error"]["Code"] == "TransactionCanceledException":
            return response(409, {"error": "Booking could not be cancelled"})
        raise

    # Publish domain event to EventBridge -> Rule audits BookingCancelled to CloudWatch Logs
    publish_domain_event(
        "BookingCancelled",
        {
            "booking_id": booking_id,
            "event_id": booking["event_id"],
            "event_title": booking.get("event_title", ""),
            "user_email": booking.get("user_email", ""),
            "quantity": qty,
            "cancelled_at": now_iso,
        },
    )

    log_event("INFO", "booking_cancelled", booking_id=booking_id, restored_seats=qty, request_id=request_id)
    return response(200, {"message": "Booking cancelled", "booking_id": booking_id})


def lambda_handler(event, context):
    http = event.get("requestContext", {}).get("http", {})
    method = http.get("method", "GET")
    raw_path = event.get("rawPath", "/")
    stage = event.get("requestContext", {}).get("stage", "")
    path = raw_path[len(f"/{stage}"):] if stage and stage != "$default" and raw_path.startswith(f"/{stage}") else raw_path
    path = path or "/"
    request_id = getattr(context, "aws_request_id", None)

    if method == "GET" and path == "/":
        return response(200, HTML_PAGE.replace("__AWS_REGION__", AWS_REGION), content_type="text/html; charset=utf-8")
    if method == "GET" and path == "/health":
        return response(200, {"status": "ok", "service": "ticket-booking-api", "region": AWS_REGION})
    if method == "GET" and path == "/events":
        return list_events()
    if method == "GET" and path == "/bookings":
        return list_bookings(event.get("queryStringParameters"))
    if method == "POST" and path == "/bookings":
        return create_booking(event.get("body"), event.get("headers"), request_id=request_id)
    if method == "DELETE" and path.startswith("/bookings/"):
        booking_id = path.split("/bookings/", 1)[1].strip("/")
        return cancel_booking(booking_id, request_id=request_id)

    return response(404, {"error": f"Route not found: {method} {path}"})

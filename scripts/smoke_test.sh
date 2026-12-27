#!/usr/bin/env bash
set -euo pipefail

if [ -z "${1:-}" ]; then
  echo "Usage: $0 <API_GATEWAY_INVOKE_URL>"
  echo "Example: $0 https://abc123.execute-api.us-east-2.amazonaws.com"
  exit 1
fi

API_URL="${1%/}"

echo "1. Health Check:"
curl -fsS -i "$API_URL/health"
echo -e "\n"

echo "2. List Events:"
curl -fsS "$API_URL/events" | python3 -m json.tool

echo "3. Create Booking:"
RESP=$(curl -fsS -X POST "$API_URL/bookings" \
  -H "Content-Type: application/json" \
  -d '{"event_id":"bus-pune-mumbai","user_email":"test@example.com","quantity":2}')
echo "$RESP" | python3 -m json.tool

echo "4. Wait 3s for SQS Worker -> List Bookings:"
sleep 3
curl -fsS "$API_URL/bookings" | python3 -m json.tool

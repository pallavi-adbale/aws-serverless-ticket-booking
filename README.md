<div align="center">

# Serverless Bus Ticket Booking

**No double-booked seats. Zero idle servers.**

![Python](https://img.shields.io/badge/Python-3.12-3776AB?style=flat-square&logo=python&logoColor=white)
![AWS](https://img.shields.io/badge/AWS-us--east--2-FF9900?style=flat-square&logo=amazonaws&logoColor=white)
![Terraform](https://img.shields.io/badge/IaC-Terraform-7B42BC?style=flat-square&logo=terraform&logoColor=white)
![Unit Tests](https://img.shields.io/badge/Tests-12%2F12_passing-22C55E?style=flat-square)
[![Demo](https://img.shields.io/badge/Demo-GitHub_Pages-0284C7?style=flat-square)](https://pallavi-adbale.github.io/aws-serverless-ticket-booking/demo/)

</div>

A serverless bus ticket booking app for three Pune routes (Mumbai, Goa, Bengaluru), built on AWS with modular Terraform and Python 3.12. Deployed and tested live in `us-east-2`, screenshotted end to end, and destroyed right after so nothing stays running.

![Architecture](architecture-diagram.svg)

## What it does

| Feature | How | Why it matters |
|---|---|---|
| Public API + UI | API Gateway HTTP API v2 → `booking-api` Lambda | One HTTPS entry point with CORS, throttling, and JSON access logs |
| Serverless compute | 2 Python 3.12 Lambdas on ARM64 (Graviton2) | Scales from zero; no EC2, ALB, RDS, or NAT Gateway idle cost |
| Atomic seat locking | DynamoDB `TransactWriteItems` (`available_seats >= :q`) | Two buyers racing for the last seat cannot both succeed |
| Idempotent retries | `Idempotency-Key` hashed to deterministic `booking_id` | Double-clicks or flaky-network retries return `200`, not a second booking |
| Event routing | EventBridge custom bus + 7d/30d archive + 2 rules | `booking-api` emits events without knowing about SQS, S3, or SNS |
| Async fulfillment | SQS Standard + 14-day DLQ after 3 receives | Poison messages park in the DLQ instead of blocking healthy bookings |
| Worker + receipts | `ticket-worker` Lambda (`ReportBatchItemFailures`) | Uploads encrypted (`AES256`) JSON receipt to S3, updates status to `CONFIRMED`, sends email |
| Cancel + audit | `BookingCancelled` rule fans out to Logs + SNS | Restores seats, sets 90d TTL, writes audit log, and emails cancellation — no extra Lambda |
| Observe | 4 CloudWatch alarms + dashboard + structured JSON logs | API errors, Worker errors, 5xx, and DLQ depth alert via SNS |

Tested live end to end in `us-east-2`: `BKG-7EC75374DE7A` (`CONFIRMED`, Pune → Mumbai ₹550, receipt archived in S3) and `BKG-4B58D6E4E4DC` / `BKG-6DFFC9C35EE9` (`CANCELLED`, seats restored, logged under `/aws/events/ticket-booking-dev-cancelled`) → full `terraform destroy`.

## Live verification screenshots

Emails are blurred for privacy.

### 1. Live Web UI
Shows the 3 Pune bus routes with INR fares, live seat counts, and the bookings table (`CONFIRMED` / `CANCELLED`).

![Live Bus Booking Web UI](screenshot/01-web-ui.png)

### 2. SNS Email Notifications
Confirmation email sent by `ticket-worker` on booking and cancellation notice from EventBridge → SNS.

![Gmail SNS Confirm & Cancel Emails](screenshot/02-gmail-emails.png)

### 3. DynamoDB Tables
Saved booking records (`booking_id`, timestamps, route, status, and S3 receipt key) in `ticket-booking-dev-bookings`.

![DynamoDB Tables](screenshot/03-dynamodb-tables.png)

### 4. EventBridge Custom Bus & Rules
Custom bus `ticket-booking-dev-bus` with both enabled rules: `booking-created` and `booking-cancelled`.

![EventBridge Rules](screenshot/04-eventbridge-rules.png)

### 5. SQS Main Queue & DLQ
Main processing queue and 14-day dead-letter queue (`0` stuck or failed messages).

![SQS Queue and DLQ](screenshot/05-sqs-dlq.png)

### 6. S3 Receipt JSON
Encrypted (`AES256`) JSON receipts uploaded by `ticket-worker` under `receipts/BKG-*.json`.

![S3 Encrypted Receipt](screenshot/06-s3-receipt.png)

### 7. CloudWatch Dashboard
Live graphs for API traffic, latency, Lambda invocations, SQS/DLQ depth, and DynamoDB RCU/WCU.

![CloudWatch Dashboard](screenshot/07-cloudwatch-dashboard.png)

### 8. Cancellation Audit Log
Cancellation log streams under `/aws/events/ticket-booking-dev-cancelled` written directly by EventBridge.

![Cancellation Audit Log](screenshot/08-cancel-audit-log.png)

## API

| Method + path | Success | Errors |
|---|---|---|
| `GET /` | `200` interactive HTML UI | - |
| `GET /health` | `200` `{"status":"ok","service":"ticket-booking-api"}` | - |
| `GET /events` | `200` bus routes + live `available_seats` | - |
| `GET /bookings` | `200` recent bookings (`?email=...` uses GSI) | - |
| `POST /bookings` | `201` (`PENDING`), or `200` (`idempotent_replay: true`) | `400` bad input / qty 1–10, `404` unknown route, `409` not enough seats |
| `DELETE /bookings/{id}` | `200` cancelled + seats restored | `404` unknown id, `409` already cancelled |

<details>
<summary><b>Architecture as code (mermaid)</b></summary>

```mermaid
flowchart TD

subgraph group_edge["Entry and auth"]
  node_apigw["API Gateway HTTP API v2<br/>[modules/api]"]
  node_cognito["Cognito JWT (optional prod)<br/>[modules/auth]"]
end

subgraph group_api["Booking API"]
  node_api["booking-api Lambda<br/>[booking_api/handler.py]"]
  node_events[("DynamoDB: events<br/>[modules/data]")]
  node_bookings[("DynamoDB: bookings<br/>[modules/data]")]
end

subgraph group_async["Async processing"]
  node_eb["EventBridge bus + archive<br/>[modules/messaging]"]
  node_sqs["SQS queue<br/>[modules/messaging]"]
  node_dlq["SQS DLQ (14d)<br/>[modules/messaging]"]
  node_worker["ticket-worker Lambda<br/>[ticket_worker/handler.py]"]
  node_s3[("S3 receipts (AES-256)<br/>[modules/data]")]
  node_sns["SNS notifications<br/>[modules/messaging]"]
end

subgraph group_ops["Observability"]
  node_cw["CloudWatch logs, 4 alarms, dashboard<br/>[modules/observability]"]
  node_audit["Cancellation audit logs<br/>[modules/messaging]"]
  node_alerts["SNS ops alerts<br/>[modules/messaging]"]
end

node_user(("Passenger"))
node_mail(("Email inbox"))

node_user -->|"HTTPS + Idempotency-Key"| node_apigw
node_cognito -.->|"JWT check (prod)"| node_apigw
node_apigw -->|"Invoke"| node_api
node_api -->|"TransactWriteItems"| node_events
node_api -->|"TransactWriteItems"| node_bookings
node_api -->|"PutEvents"| node_eb
node_eb -->|"BookingCreated ($.detail)"| node_sqs
node_eb -->|"BookingCancelled"| node_audit
node_eb -->|"BookingCancelled (transformer)"| node_sns
node_sqs -->|"BatchItemFailures"| node_worker
node_sqs -->|"after 3 retries"| node_dlq
node_worker -->|"PutObject AES256"| node_s3
node_worker -->|"PENDING → CONFIRMED"| node_bookings
node_worker -->|"Publish confirmation"| node_sns
node_sns -->|"email"| node_mail
node_cw -->|"errors / 5xx / DLQ"| node_alerts
node_alerts -->|"ops email"| node_mail
```

</details>

<details>
<summary><b>Deploy (Terraform, us-east-2)</b></summary>

**Windows PowerShell (keyless `aws login`, no root access keys):**
```powershell
aws login --region us-east-2
$c = aws configure export-credentials --format process | ConvertFrom-Json
$env:AWS_ACCESS_KEY_ID = $c.AccessKeyId
$env:AWS_SECRET_ACCESS_KEY = $c.SecretAccessKey
$env:AWS_SESSION_TOKEN = $c.SessionToken
$env:AWS_REGION = "us-east-2"

cd terraform
terraform init
terraform apply -var-file="envs/dev.tfvars" `
  -var="notification_email=you@example.com" `
  -var="alert_email=you@example.com"

# Optional smoke test (checks idempotent replay)
..\scripts\smoke_test.ps1 -ApiUrl (terraform output -raw api_url)

# Clean up
terraform destroy -var-file="envs/dev.tfvars" `
  -var="notification_email=you@example.com" `
  -var="alert_email=you@example.com"
```

**AWS CloudShell (`us-east-2`):**
```bash
mkdir -p ~/.local/bin
curl -fsSL https://releases.hashicorp.com/terraform/1.10.5/terraform_1.10.5_linux_amd64.zip -o /tmp/tf.zip
unzip -o /tmp/tf.zip -d ~/.local/bin && rm /tmp/tf.zip
export PATH="$HOME/.local/bin:$PATH"

git clone https://github.com/pallavi-adbale/aws-serverless-ticket-booking.git
cd aws-serverless-ticket-booking/terraform
terraform init
terraform apply -var-file="envs/dev.tfvars" \
  -var="notification_email=you@example.com" \
  -var="alert_email=you@example.com"

../scripts/smoke_test.sh "$(terraform output -raw api_url)"

terraform destroy -var-file="envs/dev.tfvars" \
  -var="notification_email=you@example.com" \
  -var="alert_email=you@example.com"
```

Confirm both AWS SNS subscription emails in your inbox after `apply`. Note: only `envs/dev.tfvars` (with local state) was deployed in the test run; `terraform/bootstrap/` and `envs/prod.tfvars` are included as configs only.

</details>

<details>
<summary><b>Repo map</b></summary>

```text
terraform/modules/data/           DynamoDB events & bookings (GSI, TTL) + S3 receipts (AES-256, TLS-only)
terraform/modules/messaging/      EventBridge bus/archive/rules, SQS + 14d DLQ, SNS topics & policies
terraform/modules/compute/        archive_file zips, scoped IAM roles, ARM64 Lambdas, SQS ESM
terraform/modules/api/            API Gateway HTTP API v2, CORS, throttling, JSON access logs
terraform/modules/auth/           Optional Cognito User Pool & JWT authorizer (enable_auth toggle)
terraform/modules/observability/  4 CloudWatch alarms + overview dashboard
terraform/bootstrap/              Remote S3 state bucket config (use_lockfile = true, not deployed)
terraform/envs/                   dev.tfvars (tested) and prod.tfvars (PITR, deletion protection, JWT)
lambdas/booking_api/handler.py    XSS-safe UI, REST API, atomic DDB writes, idempotency, EventBridge emit
lambdas/ticket_worker/handler.py  SQS consumer, S3 receipt upload, conditional confirm, SNS publish
scripts/smoke_test.{ps1,sh}       End-to-end health, booking, idempotency replay & status check
tests/test_handlers.py            12 unit tests using mocked AWS clients (isolated importlib loading)
iam-policies/                     Standalone reference IAM policy JSONs
demo/index.html                   Static client-side demo (seat picker, event flow simulator, zero AWS)
architecture-diagram.svg          Vector architecture diagram
screenshot/                       8 blurred live AWS, Web UI & Gmail screenshots
```

</details>

<details>
<summary><b>Tradeoffs and bugs fixed</b></summary>

| Decision / Issue | Chose / Fixed | Rejected / Root cause | Why |
|---|---|---|---|
| Networking | No VPC / NAT Gateway | Private VPC + NAT | All services use IAM-authenticated HTTPS; avoids ~$32/mo idle NAT cost |
| API layer | HTTP API v2 | REST API v1 | Lower latency and much cheaper for Lambda proxy integrations |
| Seat locking | DynamoDB `TransactWriteItems` | Read-then-write check | Read-then-write oversells under concurrent requests |
| Customer emails | SNS (demo only) | Claiming dynamic email | SNS only notifies confirmed subscribers; real per-passenger mail needs Amazon SES |
| `coalesce()` plan error | `var.enable_auth ? ... : ""` | `coalesce(client_id, "")` | `coalesce` rejects empty strings when `client_id` is `null` in `dev` |
| EventBridge template | Single-line `input_template` | HCL `\n` newlines | Raw newlines in `input_template` are rejected by AWS at apply time |
| Python test import bug | `importlib` isolated loading | Two `import handler` calls | Python cached `booking_api` under `sys.modules["handler"]` over `ticket_worker` |
| Stale `aws login` token | Clear `Env:AWS_*` before export | Re-running `export-credentials` | Existing expired env vars overrode fresh `aws login` profile tokens |
| Seed event drift | `lifecycle { ignore_changes = [item] }` | Managed item overwrite | Future `terraform apply` runs must not reset live `available_seats` |
| Lambda compute | Python 3.12 on `arm64` | `x86_64` | Better price-performance on Graviton2 |

</details>

<details>
<summary><b>Unit tests and static demo</b></summary>

```bash
pip install boto3
python -m unittest discover -s tests -v
```

`demo/index.html` runs completely in the browser (`localStorage`, no AWS required). To host it free on GitHub Pages: **Settings → Pages → `main` / `(root)` → Save**.

</details>

---
<div align="center">
Build · Learn · Document · Grow - Serverless Bus Ticket Booking, an AWS learning project (`us-east-2`).
</div>

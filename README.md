# Serverless Bus Ticket Booking (AWS + Terraform)

A serverless bus ticket booking app built on AWS (`us-east-2`) using Terraform and Python 3.12. Users can browse three bus routes from Pune, book seats, cancel bookings, view JSON receipts stored in S3, and receive email notifications via SNS.

I deployed and tested the `dev` environment live on AWS, saved the screenshots below, and ran `terraform destroy` afterwards so nothing keeps running.

## What I Used

- **API Gateway (HTTP API v2)** – routes HTTP requests to the API Lambda
- **AWS Lambda (Python 3.12, ARM64)** – two functions: `booking-api` (UI + REST API) and `ticket-worker` (background receipt and confirmation job)
- **DynamoDB** – `events` table (routes and seat counts) and `bookings` table (`user_email-index` GSI and TTL for cancelled records)
- **EventBridge** – custom bus with two rules: `BookingCreated` goes to SQS, `BookingCancelled` goes to CloudWatch Logs and SNS
- **SQS + DLQ** – main queue for async booking processing and a 14-day dead-letter queue after 3 failed retries
- **S3** – private bucket storing encrypted (`AES256`) JSON receipts
- **SNS** – sends booking confirmation, cancellation, and CloudWatch alarm emails to subscribed addresses
- **CloudWatch** – Lambda logs, API Gateway access logs, cancellation audit logs, 4 alarms, and a dashboard
- **Terraform** – creates and destroys the whole stack using separate modules (`data`, `messaging`, `compute`, `api`, `auth`, `observability`)

## Architecture

![Serverless Bus Ticket Booking AWS Architecture](architecture-diagram.svg)

## How It Works

1. **Browse routes (`GET /`, `GET /events`):** The `booking-api` Lambda serves a simple HTML page showing three routes from Pune:
   - Pune → Mumbai (Shivneri AC Volvo, ₹550, 40 seats)
   - Pune → Goa (Purple AC Sleeper, ₹1250, 32 seats)
   - Pune → Bengaluru (VRL Multi-Axle Sleeper, ₹1499, 36 seats)
2. **Book seats (`POST /bookings`):** Uses DynamoDB `TransactWriteItems` with `available_seats >= :q` so seats cannot go negative if two requests arrive at the same time. It also checks an `Idempotency-Key` header to avoid duplicate bookings on retries. After saving the booking as `PENDING`, it sends a `BookingCreated` event to EventBridge.
3. **Process booking in the background:** EventBridge forwards `BookingCreated` to SQS. The `ticket-worker` Lambda reads the message, uploads a JSON receipt to S3, changes the booking status to `CONFIRMED`, and publishes a confirmation email to SNS.
4. **Cancel booking (`DELETE /bookings/{id}`):** Marks the booking as `CANCELLED` (with a 90-day TTL), adds the seats back to `events`, and sends `BookingCancelled` to EventBridge. That rule writes an audit entry to CloudWatch Logs and sends a cancellation email via SNS.

## Screenshots (from live `us-east-2` run)

### 1. Live Web UI
Shows the 3 Pune bus routes with INR fares, live seat counts, and bookings table (`CONFIRMED` / `CANCELLED`).

![Live Bus Booking Web UI](screenshot/01-web-ui.png)

### 2. SNS Email Notifications
Confirmation email sent by `ticket-worker` on booking and cancellation email sent by EventBridge → SNS.

![Gmail SNS Confirm & Cancel Emails](screenshot/02-gmail-emails.png)

### 3. DynamoDB Tables
Saved booking records (`booking_id`, passenger email, status, and S3 receipt key) in DynamoDB.

![DynamoDB Tables](screenshot/03-dynamodb-tables.png)

### 4. EventBridge Custom Bus & Rules
Custom bus `ticket-booking-dev-bus` with both enabled rules: `booking-created` and `booking-cancelled`.

![EventBridge Rules](screenshot/04-eventbridge-rules.png)

### 5. SQS Main Queue & DLQ
Main processing queue and 14-day dead-letter queue (`0` stuck or failed messages).

![SQS Queue and DLQ](screenshot/05-sqs-dlq.png)

### 6. S3 Receipt JSON
Encrypted (`AES256`) JSON ticket receipt uploaded by `ticket-worker` under `receipts/BKG-*.json`.

![S3 Encrypted Receipt](screenshot/06-s3-receipt.png)

### 7. CloudWatch Dashboard
Live graphs for API traffic, latency, Lambda invocations, SQS/DLQ depth, and DynamoDB RCU/WCU.

![CloudWatch Dashboard](screenshot/07-cloudwatch-dashboard.png)

### 8. Cancellation Audit Log
Cancellation log stream under `/aws/events/ticket-booking-dev-cancelled` written by EventBridge.

![Cancellation Audit Log](screenshot/08-cancel-audit-log.png)

## Project Files

```text
aws-serverless-ticket-booking/
├── terraform/
│   ├── bootstrap/                # S3 remote state bucket (not deployed in this test run)
│   ├── envs/dev.tfvars           # Used for the live test run
│   ├── envs/prod.tfvars          # Sample prod settings (enables Cognito and PITR)
│   └── modules/                  # data, messaging, compute, api, auth, observability
├── lambdas/
│   ├── booking_api/handler.py    # Web UI, API routes, DynamoDB transactions, EventBridge
│   └── ticket_worker/handler.py  # SQS consumer, S3 receipt upload, DynamoDB update, SNS
├── scripts/
│   ├── smoke_test.ps1            # PowerShell test script
│   └── smoke_test.sh             # Bash test script
├── tests/test_handlers.py        # Unit tests with mocked AWS clients
├── iam-policies/                 # Standalone reference IAM policies
├── demo/index.html               # Static browser demo (mocked data, no AWS needed)
├── architecture-diagram.svg      # Architecture diagram
└── screenshot/                   # Screenshots from the live AWS run
```

## API Routes

- `GET /` – web UI
- `GET /health` – health check
- `GET /events` – list bus routes and seat counts
- `GET /bookings` – list bookings (supports `?email=...`)
- `POST /bookings` – create booking (`Idempotency-Key` header optional)
- `DELETE /bookings/{id}` – cancel booking and restore seats

## How to Run

### Windows PowerShell (with `aws login`)

```powershell
# Authenticate (no access keys needed)
aws login --region us-east-2
$c = aws configure export-credentials --format process | ConvertFrom-Json
$env:AWS_ACCESS_KEY_ID = $c.AccessKeyId
$env:AWS_SECRET_ACCESS_KEY = $c.SecretAccessKey
$env:AWS_SESSION_TOKEN = $c.SessionToken
$env:AWS_REGION = "us-east-2"

# Deploy
cd terraform
terraform init
terraform apply -var-file="envs/dev.tfvars" `
  -var="notification_email=you@example.com" `
  -var="alert_email=you@example.com"

# Optional smoke test
..\scripts\smoke_test.ps1 -ApiUrl (terraform output -raw api_url)

# Clean up
terraform destroy -var-file="envs/dev.tfvars" `
  -var="notification_email=you@example.com" `
  -var="alert_email=you@example.com"
```

### AWS CloudShell

```bash
# Install Terraform in CloudShell (no sudo)
mkdir -p ~/.local/bin
curl -fsSL https://releases.hashicorp.com/terraform/1.10.5/terraform_1.10.5_linux_amd64.zip -o /tmp/tf.zip
unzip -o /tmp/tf.zip -d ~/.local/bin && rm /tmp/tf.zip
export PATH="$HOME/.local/bin:$PATH"

# Deploy
git clone https://github.com/<your-username>/aws-serverless-ticket-booking.git
cd aws-serverless-ticket-booking/terraform
terraform init
terraform apply -var-file="envs/dev.tfvars" \
  -var="notification_email=you@example.com" \
  -var="alert_email=you@example.com"

# Optional smoke test
../scripts/smoke_test.sh "$(terraform output -raw api_url)"

# Clean up
terraform destroy -var-file="envs/dev.tfvars" \
  -var="notification_email=you@example.com" \
  -var="alert_email=you@example.com"
```

After running `terraform apply`, open your email inbox and confirm both AWS SNS subscription emails so notifications arrive.

## Static Browser Demo

Open `demo/index.html` in a browser to click through a mocked version of the booking flow without deploying anything to AWS. To host it on GitHub Pages, go to **Settings → Pages**, pick `main` and `/ (root)`, and open `https://<your-username>.github.io/aws-serverless-ticket-booking/demo/`.

## Unit Tests

```bash
pip install boto3
python -m unittest discover -s tests -v
```

## Notes and Limitations

- **SNS email behavior:** SNS only sends emails to addresses that are subscribed and confirmed on the topic. In the live test, notifications went to my confirmed inbox even when another passenger email was entered in the form. For real per-passenger emails, Amazon SES would be the right service.
- **Not deployed in the test run:** `terraform/bootstrap/` (remote S3 state) and `envs/prod.tfvars` (Cognito JWT auth, PITR, deletion protection) are included in the repo, but I only deployed and tested `envs/dev.tfvars` with local Terraform state.
- **Security basics:** Lambda IAM roles are scoped to their specific tables, queues, bus, log groups, S3 prefix, and SNS topic. The S3 bucket blocks public access, encrypts objects with `AES256`, and requires HTTPS.
- **Clean up:** I ran `terraform destroy` right after verifying and taking screenshots, so no AWS resources are currently running.

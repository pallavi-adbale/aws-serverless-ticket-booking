param(
  [Parameter(Mandatory = $true)]
  [string]$ApiUrl
)

$ErrorActionPreference = "Stop"
$base = $ApiUrl.TrimEnd("/")

Write-Host "1. Health Check:" -ForegroundColor Cyan
Invoke-RestMethod -Uri "$base/health" -Method Get | ConvertTo-Json -Depth 5

Write-Host "`n2. List Events:" -ForegroundColor Cyan
Invoke-RestMethod -Uri "$base/events" -Method Get | ConvertTo-Json -Depth 5

Write-Host "`n3. Create Booking (with Idempotency-Key):" -ForegroundColor Cyan
$idemKey = [guid]::NewGuid().ToString()
$body = @{
  event_id   = "bus-pune-mumbai"
  user_email = "test@example.com"
  quantity   = 2
} | ConvertTo-Json

$created = Invoke-RestMethod -Uri "$base/bookings" -Method Post `
  -Headers @{ "Idempotency-Key" = $idemKey } `
  -ContentType "application/json" `
  -Body $body
$created | ConvertTo-Json -Depth 5

Write-Host "`n4. Replay Same Idempotency-Key (Expect idempotent_replay=true):" -ForegroundColor Cyan
Invoke-RestMethod -Uri "$base/bookings" -Method Post `
  -Headers @{ "Idempotency-Key" = $idemKey } `
  -ContentType "application/json" `
  -Body $body | ConvertTo-Json -Depth 5

Write-Host "`n5. Wait 3s for SQS Worker -> List Bookings:" -ForegroundColor Cyan
Start-Sleep -Seconds 3
Invoke-RestMethod -Uri "$base/bookings" -Method Get | ConvertTo-Json -Depth 5

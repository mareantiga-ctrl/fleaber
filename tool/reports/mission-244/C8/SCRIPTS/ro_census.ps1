# PROD read-only census helper (service role). No writes.
param()
Get-Content "$PSScriptRoot\..\..\..\..\tool\live_ops_production.env" -ErrorAction SilentlyContinue | ForEach-Object {
  if ($_ -match '^\s*#' -or $_ -match '^\s*$') { return }
  if ($_ -match '^\s*([^=]+)=(.*)$') { Set-Item -Path ("Env:"+$Matches[1].Trim()) -Value ($Matches[2].Trim().Trim('"').Trim("'")) }
}
$base = $env:SUPABASE_URL.Trim().TrimEnd('/') -replace '/rest.*$',''
function Svc($q) {
  (Invoke-WebRequest -Method Get -Uri "$base/rest/v1/$q" -Headers @{ apikey=$env:SUPABASE_SERVICE_ROLE_KEY; Authorization="Bearer $($env:SUPABASE_SERVICE_ROLE_KEY)" } -UseBasicParsing).Content
}
$q = Svc 'commerce_checkout_expire_queue?processed_at=is.null&select=attempt_id'
$h = Svc 'commerce_checkout_holds?status=eq.active&expires_at=lt.2099-01-01&select=id'
$c = Svc 'orders?status=eq.cancelado&amount_paid_cents=gt.0&select=id'
"queue_open=$((($q|ConvertFrom-Json).Count)) active_holds=$((($h|ConvertFrom-Json).Count)) cancelado_paid=$((($c|ConvertFrom-Json).Count))"

#Requires -Version 5.1
# Mission 320 — Hub bake + OVH publish PROD-only (NO-GO).
# PRESERVE live Caddy. Publish apex stripe-{success,cancel} with Hub stage.
# Tip: cursor/mission-320-e139-eleven-8260 after CI green.
$ErrorActionPreference = 'Stop'
$Repo = if ($env:FLEABER_BAKE_REPO) { $env:FLEABER_BAKE_REPO } else { 'C:\Users\Casa\Desktop\Fleaber\fleaber' }
$MainRepo = 'C:\Users\Casa\Desktop\Fleaber\fleaber'
$Stamp = '320-C1-E01'
$StampTs = Get-Date -Format 'yyyyMMdd_HHmmss'
$FullStamp = "3200-c1-e01-$StampTs"
$BuildNumber = '3200'
$Report = Join-Path $MainRepo 'tool\reports\mission-320'
$Stage = Join-Path $Report 'ovh_publish_stage'
$HubDeploy = Join-Path $Stage 'fleahub'
$RepoDeploy = Join-Path $MainRepo 'deploy\fleaber_pt'
$Evidence = Join-Path $MainRepo '00-fleahub-zips\320-work\a3-evidence'
$prodUrl = 'https://bpmpkzwnrbmuqnhgdscf.supabase.co'
$envPath = Join-Path $MainRepo 'tool\live_ops_production.env'
$Key = "$env:USERPROFILE\.ssh\fleaber_pt_ovh"
$HostName = 'ubuntu@fleaber.pt'
$PublishSh = Join-Path $MainRepo 'tool\reports\mission-272\ovh_backup_and_publish_272.sh'

Set-Location $Repo
$env:PATH = "C:\desenvolvimento\flutter\bin;$env:LOCALAPPDATA\flutter\bin;C:\flutter\bin;$env:PATH"
$gitSha = (git -C $Repo rev-parse HEAD).Trim()

New-Item -ItemType Directory -Force -Path $Stage, $HubDeploy, (Join-Path $Report 'provas'), $Evidence | Out-Null
if (Test-Path $Stage) {
  Get-ChildItem $Stage -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}
New-Item -ItemType Directory -Force -Path $Stage, $HubDeploy | Out-Null

$anon = $null
Get-Content $envPath -Encoding UTF8 | ForEach-Object {
  if ($_ -match '^\s*SUPABASE_ANON_KEY\s*=\s*(.*)$') {
    $anon = $Matches[1].Trim().Trim('"').Trim("'")
  }
}
if (-not $anon) { throw 'anon missing from live_ops_production.env' }
if ($anon -match 'fxdknzrqjenzqcvnwqqq') { throw 'TEST anon leaked' }

Write-Host "=== flutter build web PROD ($FullStamp) sha=$gitSha ==="
& flutter build web --release --base-href /fleahub/ `
  --dart-define=FLEABER_PUBLIC_REGISTRATION=true `
  --dart-define=FLEABER_ENV=production `
  --dart-define=FLEABER_WEB_HASH_URL=true `
  --dart-define=FLEABER_SUPABASE_URL=$prodUrl `
  --dart-define=FLEABER_SUPABASE_ANON_KEY=$anon `
  --dart-define=FLEABER_LIVE_BAG_SHIPPING_QUOTE=true
if ($LASTEXITCODE -ne 0) { throw "web build failed $LASTEXITCODE" }

$built = Join-Path $Repo 'build\web'
$baseLine = Select-String -Path (Join-Path $built 'index.html') -Pattern 'base href=' | Select-Object -First 1
if (-not $baseLine -or $baseLine.Line -notmatch 'base href="/fleahub/"') {
  throw "BASE_HREF_GATE FAIL: expected /fleahub/ got: $($baseLine.Line)"
}
$mainJs = Join-Path $built 'main.dart.js'
$js = Get-Content $mainJs -Raw -ErrorAction Stop
if ($js -notmatch 'bpmpkzwnrbmuqnhgdscf') {
  throw 'PROD_REF_GATE FAIL: prod supabase ref missing from main.dart.js'
}
if ($js -match 'https://fxdknzrqjenzqcvnwqqq\.supabase\.co') {
  throw 'TEST_REF_GATE FAIL: live staging supabase URL in main.dart.js'
}

Copy-Item -Recurse -Force $built\* $HubDeploy
@{
  app_name = 'fleaber'
  package_name = 'fleaber'
  mission = '320'
  stamp = $Stamp
  fleaber_build = $FullStamp
  build_number = $BuildNumber
  version = '1.0.0'
  git_sha = $gitSha
  tip_320 = $gitSha
  at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
} | ConvertTo-Json | Set-Content -Encoding UTF8 (Join-Path $HubDeploy 'version.json')

# Apex Stripe bridges (Mission 320 G9) — copy into stage root for publish script.
$ApexStage = Join-Path $Stage 'apex'
New-Item -ItemType Directory -Force -Path (Join-Path $ApexStage 'stripe-success'), (Join-Path $ApexStage 'stripe-cancel') | Out-Null
Copy-Item -Force (Join-Path $RepoDeploy 'stripe-success\index.html') (Join-Path $ApexStage 'stripe-success\index.html')
Copy-Item -Force (Join-Path $RepoDeploy 'stripe-cancel\index.html') (Join-Path $ApexStage 'stripe-cancel\index.html')

Write-Host "=== OVH publish $Stamp ==="
if (-not (Test-Path $Key)) { throw "SSH key missing: $Key" }
if (-not (Test-Path $PublishSh)) { throw "publish sh missing: $PublishSh" }
# Prefer existing 272 publish helper; also scp apex bridges.
& bash $PublishSh $Stage $Stamp
if ($LASTEXITCODE -ne 0) { throw "publish failed $LASTEXITCODE" }

scp -i $Key -o StrictHostKeyChecking=accept-new `
  (Join-Path $ApexStage 'stripe-success\index.html') `
  "${HostName}:/var/www/fleaber-pt/current/stripe-success/index.html"
scp -i $Key -o StrictHostKeyChecking=accept-new `
  (Join-Path $ApexStage 'stripe-cancel\index.html') `
  "${HostName}:/var/www/fleaber-pt/current/stripe-cancel/index.html"

$ver = Invoke-RestMethod 'https://fleaber.pt/fleahub/version.json'
if ($ver.stamp -ne $Stamp) { throw "HUB_STAMP_GATE FAIL: live=$($ver.stamp) expected=$Stamp" }
Write-Host "HUB OK stamp=$($ver.stamp) build=$($ver.fleaber_build) sha=$($ver.git_sha)"
$ver | ConvertTo-Json | Set-Content -Encoding UTF8 (Join-Path $Evidence 'hub_320_version.json')

#Requires -Version 5.1
# Mission 312 E81 FINAL — Hub bake + OVH publish PROD-only (NO-GO comercial) stamp 312-C1-E02 / 3121.
$ErrorActionPreference = 'Stop'
$Repo = if ($env:FLEABER_BAKE_REPO) { $env:FLEABER_BAKE_REPO } else { 'C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a3-312' }
$MainRepo = 'C:\Users\Casa\Desktop\Fleaber\fleaber'
$Stamp = '312-C1-E02'
$StampTs = Get-Date -Format 'yyyyMMdd_HHmmss'
$FullStamp = "3121-c1-e02-$StampTs"
$BuildNumber = '3121'
$Report = Join-Path $MainRepo 'tool\reports\mission-312'
$Stage = Join-Path $Report 'ovh_publish_stage'
$HubDeploy = Join-Path $Stage 'fleahub'
# Prefer tip worktree deploy (assetlinks / stamps from E81 #47+), not dirty main checkout.
$RepoDeploy = Join-Path $Repo 'deploy\fleaber_pt'
if (-not (Test-Path (Join-Path $RepoDeploy '.well-known\assetlinks.json'))) {
  $RepoDeploy = Join-Path $MainRepo 'deploy\fleaber_pt'
}
$Evidence = Join-Path $MainRepo '00-fleahub-zips\312-work\a3-e81-bake-evidence'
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
$catalog = Join-Path $built 'assets\assets\jsons\live_cover_catalog.json'
if (-not (Test-Path $catalog)) {
  throw "ASSET_GATE FAIL: missing $catalog"
}
$mainJs = Join-Path $built 'main.dart.js'
$js = Get-Content $mainJs -Raw -ErrorAction Stop
if ($js -notmatch 'bpmpkzwnrbmuqnhgdscf') {
  throw 'PROD_REF_GATE FAIL: prod supabase ref missing from main.dart.js'
}
# Fail-closed guard string may still mention the forbidden TEST ref; refuse only if
# it appears as a live URL host (not the refusal message).
if ($js -match 'https://fxdknzrqjenzqcvnwqqq\.supabase\.co') {
  throw 'TEST_REF_GATE FAIL: live staging supabase URL in main.dart.js'
}
Write-Host 'BASE_HREF_OK + CATALOG_OK + PROD_REF_OK'

robocopy $built $HubDeploy /MIR /NFL /NDL /NJH /NJS /nc /ns /np | Out-Null
$ensureStatic = Join-Path $MainRepo 'tool\ovh_ensure_hub_web_static.ps1'
if (Test-Path $ensureStatic) {
  & $ensureStatic -HubDeploy $HubDeploy -RepoDeployRoot $RepoDeploy
}

Set-Content (Join-Path $HubDeploy 'FLEABER_BUILD_STAMP.txt') $FullStamp -Encoding utf8
$ver = @{
  app_name = 'fleaber'; version = '1.0.0'; build_number = $BuildNumber
  package_name = 'fleaber'; fleaber_build = $FullStamp
  stamp = $Stamp; mission = '312'; git_sha = $gitSha
  at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
} | ConvertTo-Json -Compress
Set-Content (Join-Path $HubDeploy 'version.json') $ver -Encoding utf8

Copy-Item (Join-Path $HubDeploy 'FLEABER_BUILD_STAMP.txt') (Join-Path $RepoDeploy 'fleahub\FLEABER_BUILD_STAMP.txt') -Force
Copy-Item (Join-Path $HubDeploy 'version.json') (Join-Path $RepoDeploy 'fleahub\version.json') -Force

$apex = @{
  service = 'fleaber-pt'; host = 'ovh'; stamp = $Stamp
  status = 'ok'; fleaber_build = $BuildNumber; mission = '312'; git_sha = $gitSha
} | ConvertTo-Json -Compress
Set-Content (Join-Path $Stage 'version.json') $apex -Encoding utf8
Set-Content (Join-Path $RepoDeploy 'version.json') $apex -Encoding utf8

Copy-Item (Join-Path $RepoDeploy 'index.html') (Join-Path $Stage 'index.html') -Force
if (Test-Path (Join-Path $RepoDeploy 'hub.html')) {
  Copy-Item (Join-Path $RepoDeploy 'hub.html') (Join-Path $Stage 'hub.html') -Force
}
# Preserve DE-312-13 stripe bridge HTML across Hub releases (apex + fleahub).
foreach ($bridge in @('stripe-success', 'stripe-cancel')) {
  $apexSrc = Join-Path $RepoDeploy $bridge
  if (-not (Test-Path (Join-Path $apexSrc 'index.html'))) {
    $apexSrc = Join-Path $MainRepo "deploy\fleaber_pt\$bridge"
  }
  if (Test-Path (Join-Path $apexSrc 'index.html')) {
    $apexDst = Join-Path $Stage $bridge
    New-Item -ItemType Directory -Force -Path $apexDst | Out-Null
    Copy-Item (Join-Path $apexSrc 'index.html') (Join-Path $apexDst 'index.html') -Force
  }
  $hubSrc = Join-Path $RepoDeploy "fleahub\$bridge"
  if (-not (Test-Path (Join-Path $hubSrc 'index.html'))) {
    $hubSrc = Join-Path $MainRepo "deploy\fleaber_pt\fleahub\$bridge"
  }
  if (Test-Path (Join-Path $hubSrc 'index.html')) {
    $hubDst = Join-Path $HubDeploy $bridge
    New-Item -ItemType Directory -Force -Path $hubDst | Out-Null
    Copy-Item (Join-Path $hubSrc 'index.html') (Join-Path $hubDst 'index.html') -Force
  }
}
$wkSrc = Join-Path $RepoDeploy '.well-known'
$wkDst = Join-Path $Stage '.well-known'
New-Item -ItemType Directory -Force -Path $wkDst | Out-Null
$assetLinks = Join-Path $wkSrc 'assetlinks.json'
if (-not (Test-Path $assetLinks)) {
  $assetLinks = Join-Path $MainRepo 'tool\reports\mission-311\ovh_publish_stage\.well-known\assetlinks.json'
}
if (-not (Test-Path $assetLinks)) { throw "assetlinks.json missing ($wkSrc and 311 fallback)" }
Copy-Item $assetLinks (Join-Path $wkDst 'assetlinks.json') -Force
New-Item -ItemType Directory -Force -Path $wkSrc | Out-Null
$wkSrcAsset = Join-Path $wkSrc 'assetlinks.json'
$srcResolved = (Resolve-Path $assetLinks).Path
$dstResolved = if (Test-Path $wkSrcAsset) { (Resolve-Path $wkSrcAsset).Path } else { '' }
if ($srcResolved -ne $dstResolved) {
  Copy-Item $assetLinks $wkSrcAsset -Force
} else {
  Write-Host 'ASSETLINKS_ALREADY_IN_REPO_DEPLOY'
}
# Do NOT stage/overwrite live /etc/caddy/Caddyfile from example — A2 DE-312-13
# live handles (apex file_server + fleahub stripe bridges before SPA) must survive Hub publishes.

$Tar = Join-Path $Report 'provas\ovh_stage_312.tgz'
if (Test-Path $Tar) { Remove-Item $Tar -Force }
Push-Location $Stage
try {
  $tarArgs = @('fleahub', 'version.json', 'index.html', '.well-known')
  if (Test-Path 'hub.html') { $tarArgs += 'hub.html' }
  foreach ($bridge in @('stripe-success', 'stripe-cancel')) {
    if (Test-Path $bridge) { $tarArgs += $bridge }
  }
  & tar -czf $Tar @tarArgs
  if ($LASTEXITCODE -ne 0) { throw "tar failed $LASTEXITCODE" }
} finally { Pop-Location }

Write-Host '=== scp + publish ==='
scp -i $Key -o StrictHostKeyChecking=accept-new $Tar "${HostName}:/tmp/ovh_stage_312.tgz"
scp -i $Key -o StrictHostKeyChecking=accept-new $PublishSh "${HostName}:/tmp/ovh_backup_and_publish_312.sh"

$remote = @"
set -euo pipefail
sed -i 's/\r$//' /tmp/ovh_backup_and_publish_312.sh
rm -rf /tmp/ovh_stage_312
mkdir -p /tmp/ovh_stage_312
tar -xzf /tmp/ovh_stage_312.tgz -C /tmp/ovh_stage_312
bash /tmp/ovh_backup_and_publish_312.sh $Stamp /tmp/ovh_stage_312 | tee /tmp/ovh_publish_312.log
if [ -f /tmp/ovh_stage_312/index.html ]; then
  sudo cp /tmp/ovh_stage_312/index.html /var/www/fleaber-pt/current/index.html
  echo APEX_INDEX_COPIED
fi
if [ -f /tmp/ovh_stage_312/hub.html ]; then
  sudo cp /tmp/ovh_stage_312/hub.html /var/www/fleaber-pt/current/hub.html || true
fi
if [ -f /tmp/ovh_stage_312/version.json ]; then
  sudo cp /tmp/ovh_stage_312/version.json /var/www/fleaber-pt/current/version.json || true
fi
if [ -d /tmp/ovh_stage_312/.well-known ]; then
  sudo mkdir -p /var/www/fleaber-pt/current/.well-known
  sudo cp -r /tmp/ovh_stage_312/.well-known/. /var/www/fleaber-pt/current/.well-known/
fi
# Preserve / restore DE-312-13 stripe bridge HTML into the new release tree.
for d in stripe-success stripe-cancel fleahub/stripe-success fleahub/stripe-cancel; do
  if [ -f "/tmp/ovh_stage_312/\$d/index.html" ]; then
    sudo mkdir -p "/var/www/fleaber-pt/current/\$d"
    sudo cp "/tmp/ovh_stage_312/\$d/index.html" "/var/www/fleaber-pt/current/\$d/index.html"
    echo STRIPE_BRIDGE_COPIED \$d
  fi
done
echo 'CADDY_LEFT_INTACT (no example overwrite)'
echo '--- probes ---'
curl -fsS https://fleaber.pt/fleahub/version.json; echo
curl -fsS https://fleaber.pt/fleahub/FLEABER_BUILD_STAMP.txt; echo
curl -sS -o /dev/null -w "apex:%{http_code}`n" https://fleaber.pt/ || true
curl -sS -o /tmp/br.html -w "stripe_success:%{http_code}`n" https://fleaber.pt/stripe-success/ || true
"@
$remotePath = Join-Path $Report 'provas\remote_publish_312.sh'
$remoteUnix = ($remote -replace "`r`n", "`n") -replace "`r", "`n"
[System.IO.File]::WriteAllText($remotePath, $remoteUnix, [System.Text.UTF8Encoding]::new($false))
scp -i $Key -o StrictHostKeyChecking=accept-new $remotePath "${HostName}:/tmp/remote_publish_312.sh"
$pubLog = Join-Path $Report 'provas\publish_312.log'
ssh -i $Key -o StrictHostKeyChecking=accept-new $HostName "sed -i 's/\r$//' /tmp/remote_publish_312.sh && bash /tmp/remote_publish_312.sh" | Tee-Object $pubLog
if (-not (Test-Path $pubLog)) { throw 'publish log missing — ssh publish failed' }
Copy-Item $pubLog (Join-Path $Evidence 'publish_312.log') -Force
@"
mission=312
stamp=$Stamp
fleaber_build=$FullStamp
build_number=$BuildNumber
git_sha=$gitSha
hub_url=https://fleaber.pt/fleahub/
supabase=bpmpkzwnrbmuqnhgdscf
published_at_utc=$((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'))
no_go_comercial=true
e81_final=true
"@ | Set-Content (Join-Path $Evidence 'hub_312_e81_publish_meta.txt') -Encoding utf8
Write-Host "HUB_PUBLISH_DONE $FullStamp"

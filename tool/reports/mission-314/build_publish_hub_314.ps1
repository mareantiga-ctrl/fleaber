#Requires -Version 5.1
# Mission 314 FINAL — Hub bake + OVH publish PROD-only (NO-GO comercial).
# PRESERVE live Caddy + Stripe TEST return bridges (do NOT overwrite /etc/caddy/Caddyfile).
# Tip must include #55 merge SHA caa57234e62182e07ce975dfd008a504afd3ab63.
$ErrorActionPreference = 'Stop'
$Repo = if ($env:FLEABER_BAKE_REPO) { $env:FLEABER_BAKE_REPO } else { 'C:\Users\Casa\Desktop\Fleaber\fleaber' }
$MainRepo = 'C:\Users\Casa\Desktop\Fleaber\fleaber'
$Stamp = '314-C1-E01'
$StampTs = Get-Date -Format 'yyyyMMdd_HHmmss'
$FullStamp = "3140-c1-e01-$StampTs"
$BuildNumber = '3140'
$ExpectedTip = 'caa57234e62182e07ce975dfd008a504afd3ab63'
$Report = Join-Path $MainRepo 'tool\reports\mission-314'
$Stage = Join-Path $Report 'ovh_publish_stage'
$HubDeploy = Join-Path $Stage 'fleahub'
$RepoDeploy = Join-Path $MainRepo 'deploy\fleaber_pt'
$Evidence = Join-Path $MainRepo '00-fleahub-zips\314-work\a3-evidence'
$prodUrl = 'https://bpmpkzwnrbmuqnhgdscf.supabase.co'
$envPath = Join-Path $MainRepo 'tool\live_ops_production.env'
$Key = "$env:USERPROFILE\.ssh\fleaber_pt_ovh"
$HostName = 'ubuntu@fleaber.pt'
$PublishSh = Join-Path $MainRepo 'tool\reports\mission-272\ovh_backup_and_publish_272.sh'

Set-Location $Repo
$env:PATH = "C:\desenvolvimento\flutter\bin;$env:LOCALAPPDATA\flutter\bin;C:\flutter\bin;$env:PATH"
$gitSha = (git -C $Repo rev-parse HEAD).Trim()

git -C $Repo merge-base --is-ancestor $ExpectedTip HEAD
if ($LASTEXITCODE -ne 0) { throw "TIP_GATE FAIL: HEAD must contain #55 merge $ExpectedTip" }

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
if ($js -match 'https://fxdknzrqjenzqcvnwqqq\.supabase\.co') {
  throw 'TEST_REF_GATE FAIL: live staging supabase URL in main.dart.js'
}
# Structural AC-0003 / Hub login path markers (baked JS).
# Dart *method names* are minified in release — do not require pickPostAuthDestination literals.
# Durable: PROD ref + Hub/App path string constants used by routing/auth.
$spotMarkers = @{
  'path_/fleahub' = ($js.Contains('/fleahub'))
  'path_homePage' = ($js.Contains('homePage'))
  'query_returnTo' = ($js.Contains('returnTo'))
  'stripe-success' = ($js.Contains('stripe-success'))
  'minified_method_pickPostAuthDestination' = ($js.Contains('pickPostAuthDestination'))
}
$spotJson = Join-Path $Evidence 'hub_structural_spots.json'
$spotOk = [bool]($spotMarkers['path_/fleahub'] -and $spotMarkers['path_homePage'] -and $spotMarkers['query_returnTo'] -and $spotMarkers['stripe-success'])
@{
  git_sha = $gitSha
  stamp = $Stamp
  tip_required = $ExpectedTip
  markers = $spotMarkers
  durable_ok = $spotOk
  note = 'method names expected minified in release; unit test is source of AC-0003 proof'
  prod_ref = ($js -match 'bpmpkzwnrbmuqnhgdscf')
  live_test_url = ($js -match 'https://fxdknzrqjenzqcvnwqqq\.supabase\.co')
} | ConvertTo-Json -Depth 4 | Set-Content $spotJson -Encoding utf8
if (-not $spotOk) {
  throw "HUB_STRUCTURAL_SPOT FAIL: $($spotMarkers | ConvertTo-Json -Compress)"
}
Write-Host 'BASE_HREF_OK + CATALOG_OK + PROD_REF_OK + AC0003_DURABLE_MARKERS_OK'

robocopy $built $HubDeploy /MIR /NFL /NDL /NJH /NJS /nc /ns /np | Out-Null
$ensureStatic = Join-Path $MainRepo 'tool\ovh_ensure_hub_web_static.ps1'
if (Test-Path $ensureStatic) {
  & $ensureStatic -HubDeploy $HubDeploy -RepoDeployRoot $RepoDeploy
}

Set-Content (Join-Path $HubDeploy 'FLEABER_BUILD_STAMP.txt') $FullStamp -Encoding utf8
$ver = @{
  app_name = 'fleaber'; version = '1.0.0'; build_number = $BuildNumber
  package_name = 'fleaber'; fleaber_build = $FullStamp
  stamp = $Stamp; mission = '314'; git_sha = $gitSha
  tip_55 = $ExpectedTip
  at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
} | ConvertTo-Json -Compress
Set-Content (Join-Path $HubDeploy 'version.json') $ver -Encoding utf8

Copy-Item (Join-Path $HubDeploy 'FLEABER_BUILD_STAMP.txt') (Join-Path $RepoDeploy 'fleahub\FLEABER_BUILD_STAMP.txt') -Force
Copy-Item (Join-Path $HubDeploy 'version.json') (Join-Path $RepoDeploy 'fleahub\version.json') -Force

$apex = @{
  service = 'fleaber-pt'; host = 'ovh'; stamp = $Stamp
  status = 'ok'; fleaber_build = $BuildNumber; mission = '314'; git_sha = $gitSha
} | ConvertTo-Json -Compress
Set-Content (Join-Path $Stage 'version.json') $apex -Encoding utf8
Set-Content (Join-Path $RepoDeploy 'version.json') $apex -Encoding utf8

Copy-Item (Join-Path $RepoDeploy 'index.html') (Join-Path $Stage 'index.html') -Force
if (Test-Path (Join-Path $RepoDeploy 'hub.html')) {
  Copy-Item (Join-Path $RepoDeploy 'hub.html') (Join-Path $Stage 'hub.html') -Force
}

# Carry Stripe TEST return bridges into stage (rsync --delete would otherwise wipe them).
foreach ($rel in @(
  'stripe-success\index.html',
  'stripe-cancel\index.html',
  'fleahub\stripe-success\index.html',
  'fleahub\stripe-cancel\index.html'
)) {
  $src = Join-Path $RepoDeploy $rel
  if (-not (Test-Path $src)) { throw "STRIPE_BRIDGE_MISSING $src" }
  $dst = Join-Path $Stage $rel
  New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
  Copy-Item $src $dst -Force
  Write-Host "STRIPE_STAGE_OK $rel"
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
# Avoid Copy-Item source==dest when assetlinks already lives under deploy/.well-known.
if ((Resolve-Path $assetLinks).Path -ne [System.IO.Path]::GetFullPath($wkSrcAsset)) {
  Copy-Item $assetLinks $wkSrcAsset -Force
}
# Keep example in stage for audit only — DO NOT install over live Caddy.
Copy-Item (Join-Path $MainRepo 'infra\ovh-fleaber-pt\Caddyfile.production.example') (Join-Path $Stage 'Caddyfile.production.example') -Force

$Tar = Join-Path $Report 'provas\ovh_stage_314.tgz'
if (Test-Path $Tar) { Remove-Item $Tar -Force }
Push-Location $Stage
try {
  $tarArgs = @(
    'fleahub', 'version.json', 'index.html', '.well-known',
    'Caddyfile.production.example',
    'stripe-success', 'stripe-cancel'
  )
  if (Test-Path 'hub.html') { $tarArgs += 'hub.html' }
  & tar -czf $Tar @tarArgs
  if ($LASTEXITCODE -ne 0) { throw "tar failed $LASTEXITCODE" }
} finally { Pop-Location }

Write-Host '=== scp + publish (Caddy UNTOUCHED) ==='
scp -i $Key -o StrictHostKeyChecking=accept-new $Tar "${HostName}:/tmp/ovh_stage_314.tgz"
scp -i $Key -o StrictHostKeyChecking=accept-new $PublishSh "${HostName}:/tmp/ovh_backup_and_publish_314.sh"

# Literal bash (single-quoted here-string) so PowerShell does not parse || / $()
$remote = @'
set -euo pipefail
sed -i 's/\r$//' /tmp/ovh_backup_and_publish_314.sh
rm -rf /tmp/ovh_stage_314
mkdir -p /tmp/ovh_stage_314
tar -xzf /tmp/ovh_stage_314.tgz -C /tmp/ovh_stage_314
# Guard: stage must carry Stripe bridges before rsync --delete
for d in stripe-success stripe-cancel fleahub/stripe-success fleahub/stripe-cancel; do
  test -f /tmp/ovh_stage_314/$d/index.html || { echo "FAIL missing stage bridge $d"; exit 3; }
done
bash /tmp/ovh_backup_and_publish_314.sh __STAMP__ /tmp/ovh_stage_314 | tee /tmp/ovh_publish_314.log
if [ -f /tmp/ovh_stage_314/index.html ]; then
  sudo cp /tmp/ovh_stage_314/index.html /var/www/fleaber-pt/current/index.html
  echo APEX_INDEX_COPIED
fi
if [ -f /tmp/ovh_stage_314/hub.html ]; then
  sudo cp /tmp/ovh_stage_314/hub.html /var/www/fleaber-pt/current/hub.html || true
fi
if [ -f /tmp/ovh_stage_314/version.json ]; then
  sudo cp /tmp/ovh_stage_314/version.json /var/www/fleaber-pt/current/version.json || true
fi
if [ -d /tmp/ovh_stage_314/.well-known ]; then
  sudo mkdir -p /var/www/fleaber-pt/current/.well-known
  sudo cp -r /tmp/ovh_stage_314/.well-known/. /var/www/fleaber-pt/current/.well-known/
fi
# CRITICAL: do NOT overwrite /etc/caddy/Caddyfile — preserve DE-312-13 Stripe file_server bridges.
echo CADDY_PRESERVED_NO_RELOAD
echo '--- probes ---'
curl -fsS https://fleaber.pt/fleahub/version.json; echo
curl -fsS https://fleaber.pt/fleahub/FLEABER_BUILD_STAMP.txt; echo
curl -sS -o /dev/null -w "apex:%{http_code}\n" https://fleaber.pt/ || true
for u in \
  https://fleaber.pt/stripe-success \
  https://fleaber.pt/stripe-cancel \
  https://fleaber.pt/fleahub/stripe-success \
  https://fleaber.pt/fleahub/stripe-cancel
do
  code=$(curl -sS -o /dev/null -w "%{http_code}" "$u" || true)
  echo "BRIDGE $u -> $code"
  test "$code" = "200" || { echo "STRIPE_BRIDGE_SMOKE_FAIL $u"; exit 4; }
done
echo STRIPE_BRIDGE_SMOKE_PASS
# Prove live Caddy still has DE-312-13 handles
sudo grep -q 'DE-312-13 fleahub stripe bridge' /etc/caddy/Caddyfile
sudo grep -q 'DE-312-13 / C1-298: apex stripe bridges' /etc/caddy/Caddyfile
echo CADDY_STRIPE_HANDLES_STILL_PRESENT
'@
$remote = $remote.Replace('__STAMP__', $Stamp)
$remotePath = Join-Path $Report 'provas\remote_publish_314.sh'
$remoteUnix = ($remote -replace "`r`n", "`n") -replace "`r", "`n"
[System.IO.File]::WriteAllText($remotePath, $remoteUnix, [System.Text.UTF8Encoding]::new($false))
scp -i $Key -o StrictHostKeyChecking=accept-new $remotePath "${HostName}:/tmp/remote_publish_314.sh"
$pubLog = Join-Path $Report 'provas\publish_314.log'
ssh -i $Key -o StrictHostKeyChecking=accept-new $HostName "sed -i 's/\r$//' /tmp/remote_publish_314.sh && bash /tmp/remote_publish_314.sh" | Tee-Object $pubLog
if (-not (Test-Path $pubLog)) { throw 'publish log missing — ssh publish failed' }
Copy-Item $pubLog (Join-Path $Evidence 'publish_314.log') -Force
@"
mission=314
stamp=$Stamp
fleaber_build=$FullStamp
build_number=$BuildNumber
git_sha=$gitSha
tip_required=$ExpectedTip
hub_url=https://fleaber.pt/fleahub/
supabase=bpmpkzwnrbmuqnhgdscf
caddy=PRESERVED_NO_RELOAD
stripe_bridges=SMOKED_200
published_at_utc=$((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'))
no_go_comercial=true
"@ | Set-Content (Join-Path $Evidence 'hub_314_publish_meta.txt') -Encoding utf8
Write-Host "HUB_PUBLISH_DONE $FullStamp"

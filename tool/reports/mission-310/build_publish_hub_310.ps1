#Requires -Version 5.1
# Mission 310 — Hub 310-C1 with explicit PROD dart-defines. Refuses publish on gate fail. NO-GO.
param(
  [switch]$SkipPublish
)
$ErrorActionPreference = 'Stop'
$Repo = 'C:\Users\Casa\Desktop\Fleaber\fleaber'
Set-Location $Repo
$env:PATH = "C:\desenvolvimento\flutter\bin;$env:PATH"

$Stamp = '310-C1'
$StampTs = Get-Date -Format 'yyyyMMdd_HHmmss'
$FullStamp = "3100-c1-$StampTs"
$BuildNumber = '3100'
$Report = Join-Path $Repo 'tool\reports\mission-310'
$Stage = Join-Path $Report 'ovh_publish_stage'
$HubDeploy = Join-Path $Stage 'fleahub'
$RepoDeploy = Join-Path $Repo 'deploy\fleaber_pt'
$Evidence = Join-Path $Repo '00-fleahub-zips\310-work\A3\a3-evidence'
$Provas = Join-Path $Repo '00-fleahub-zips\310-work\A3\provas'
$prodUrl = 'https://bpmpkzwnrbmuqnhgdscf.supabase.co'
$envPath = Join-Path $Repo 'tool\live_ops_production.env'
$Key = "$env:USERPROFILE\.ssh\fleaber_pt_ovh"
$HostName = 'ubuntu@fleaber.pt'
$PublishSh = Join-Path $Repo 'tool\reports\mission-272\ovh_backup_and_publish_272.sh'

New-Item -ItemType Directory -Force -Path $Evidence, $Provas | Out-Null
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

& powershell -NoProfile -File (Join-Path $Report 'delivery_gate_prod.ps1') -EvidenceDir $Evidence -SkipFlutterTest
if ($LASTEXITCODE -ne 0) { throw "PRE_GATE_FAIL exit=$LASTEXITCODE" }

Write-Host "=== flutter build web PROD ($FullStamp) ==="
$log = Join-Path $Evidence "hub_build_3100_$StampTs.log"
# Flutter writes informational warnings to stderr (e.g. Wasm dry-run); do not
# treat those as terminating errors under $ErrorActionPreference=Stop.
$prevEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
& flutter build web --release --base-href /fleahub/ `
  --dart-define=FLEABER_PUBLIC_REGISTRATION=true `
  --dart-define=FLEABER_ENV=production `
  --dart-define=FLEABER_WEB_HASH_URL=true `
  --dart-define=FLEABER_SUPABASE_URL=$prodUrl `
  --dart-define=FLEABER_SUPABASE_ANON_KEY=$anon `
  --dart-define=FLEABER_LIVE_BAG_SHIPPING_QUOTE=true 2>&1 | Tee-Object -FilePath $log
$flutterExit = $LASTEXITCODE
$ErrorActionPreference = $prevEap
if ($flutterExit -ne 0) { throw "web build failed $flutterExit" }

$built = Join-Path $Repo 'build\web'
$baseLine = Select-String -Path (Join-Path $built 'index.html') -Pattern 'base href=' | Select-Object -First 1
if (-not $baseLine -or $baseLine.Line -notmatch 'base href="/fleahub/"') {
  throw "BASE_HREF_GATE FAIL: $($baseLine.Line)"
}
$mainJs = Join-Path $built 'main.dart.js'

& powershell -NoProfile -File (Join-Path $Report 'delivery_gate_prod.ps1') `
  -ArtifactPath $mainJs -ArtifactKind hub-js -EvidenceDir $Evidence -SkipFlutterTest
if ($LASTEXITCODE -ne 0) { throw "HUB_ARTIFACT_GATE_FAIL exit=$LASTEXITCODE — REFUSE PUBLISH" }

robocopy $built $HubDeploy /MIR /NFL /NDL /NJH /NJS /nc /ns /np | Out-Null
$ensureStatic = Join-Path $Repo 'tool\ovh_ensure_hub_web_static.ps1'
if (Test-Path $ensureStatic) {
  & $ensureStatic -HubDeploy $HubDeploy -RepoDeployRoot $RepoDeploy
}

Set-Content (Join-Path $HubDeploy 'FLEABER_BUILD_STAMP.txt') $FullStamp -Encoding utf8
$ver = @{
  app_name = 'fleaber'; version = '1.0.0'; build_number = $BuildNumber
  package_name = 'fleaber'; fleaber_build = $FullStamp
  stamp = $Stamp; mission = '310'
  note = 'A3-310-prod-dart-define-gate-NO-GO'
  at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
} | ConvertTo-Json -Compress
Set-Content (Join-Path $HubDeploy 'version.json') $ver -Encoding utf8
Copy-Item (Join-Path $HubDeploy 'version.json') (Join-Path $Provas 'hub_3100_version.json') -Force
Copy-Item (Join-Path $HubDeploy 'FLEABER_BUILD_STAMP.txt') (Join-Path $Provas 'hub_3100_stamp.txt') -Force

Copy-Item (Join-Path $HubDeploy 'FLEABER_BUILD_STAMP.txt') (Join-Path $RepoDeploy 'fleahub\FLEABER_BUILD_STAMP.txt') -Force
Copy-Item (Join-Path $HubDeploy 'version.json') (Join-Path $RepoDeploy 'fleahub\version.json') -Force

$apex = @{
  service = 'fleaber-pt'; host = 'ovh'; stamp = $Stamp
  status = 'ok'; fleaber_build = $BuildNumber; mission = '310'
} | ConvertTo-Json -Compress
Set-Content (Join-Path $Stage 'version.json') $apex -Encoding utf8
Set-Content (Join-Path $RepoDeploy 'version.json') $apex -Encoding utf8

Copy-Item (Join-Path $RepoDeploy 'index.html') (Join-Path $Stage 'index.html') -Force
if (Test-Path (Join-Path $RepoDeploy 'hub.html')) {
  Copy-Item (Join-Path $RepoDeploy 'hub.html') (Join-Path $Stage 'hub.html') -Force
}
$wkSrc = Join-Path $RepoDeploy '.well-known'
$wkDst = Join-Path $Stage '.well-known'
New-Item -ItemType Directory -Force -Path $wkDst | Out-Null
Copy-Item (Join-Path $wkSrc 'assetlinks.json') (Join-Path $wkDst 'assetlinks.json') -Force
Copy-Item (Join-Path $Repo 'infra\ovh-fleaber-pt\Caddyfile.production.example') (Join-Path $Stage 'Caddyfile.production.example') -Force

if ($SkipPublish) {
  Write-Host "HUB_BUILD_OK_SKIP_PUBLISH $FullStamp"
  Set-Content (Join-Path $Evidence 'FULL_STAMP.txt') $FullStamp -Encoding utf8
  exit 0
}

if (-not (Test-Path $Key)) { throw "SSH key missing: $Key" }
if (-not (Test-Path $PublishSh)) { throw "publish sh missing: $PublishSh" }

$Tar = Join-Path $Provas 'ovh_stage_310.tgz'
if (Test-Path $Tar) { Remove-Item $Tar -Force }
Push-Location $Stage
try {
  $items = @('fleahub', 'version.json', 'index.html', '.well-known', 'Caddyfile.production.example')
  if (Test-Path 'hub.html') { $items += 'hub.html' }
  & tar -czf $Tar @items
  if ($LASTEXITCODE -ne 0) { throw "tar failed $LASTEXITCODE" }
} finally { Pop-Location }

Write-Host "=== scp + publish ==="
$pubLog = Join-Path $Evidence "publish_310_$StampTs.log"
scp -i $Key -o StrictHostKeyChecking=accept-new $Tar "${HostName}:/tmp/ovh_stage_310.tgz"
scp -i $Key -o StrictHostKeyChecking=accept-new $PublishSh "${HostName}:/tmp/ovh_backup_and_publish_310.sh"

$remote = @'
set -euo pipefail
sed -i 's/\r$//' /tmp/ovh_backup_and_publish_310.sh
rm -rf /tmp/ovh_stage_310
mkdir -p /tmp/ovh_stage_310
tar -xzf /tmp/ovh_stage_310.tgz -C /tmp/ovh_stage_310
bash /tmp/ovh_backup_and_publish_310.sh 310-C1 /tmp/ovh_stage_310 | tee /tmp/ovh_publish_310.log
if [ -f /tmp/ovh_stage_310/index.html ]; then
  sudo cp /tmp/ovh_stage_310/index.html /var/www/fleaber-pt/current/index.html
  echo APEX_INDEX_COPIED
fi
if [ -f /tmp/ovh_stage_310/hub.html ]; then
  sudo cp /tmp/ovh_stage_310/hub.html /var/www/fleaber-pt/current/hub.html || true
fi
if [ -f /tmp/ovh_stage_310/version.json ]; then
  sudo cp /tmp/ovh_stage_310/version.json /var/www/fleaber-pt/current/version.json || true
fi
if [ -d /tmp/ovh_stage_310/.well-known ]; then
  sudo mkdir -p /var/www/fleaber-pt/current/.well-known
  sudo cp -r /tmp/ovh_stage_310/.well-known/. /var/www/fleaber-pt/current/.well-known/
fi
if [ -f /tmp/ovh_stage_310/Caddyfile.production.example ]; then
  sudo cp /tmp/ovh_stage_310/Caddyfile.production.example /etc/caddy/Caddyfile
  sudo caddy validate --config /etc/caddy/Caddyfile
  sudo systemctl reload caddy
  echo CADDY_RELOADED
fi
echo '--- probes ---'
curl -fsS https://fleaber.pt/fleahub/version.json; echo
curl -sS -o /dev/null -w "apex:%{http_code}\n" https://fleaber.pt/ || true
'@
$remotePath = Join-Path $Evidence 'remote_publish_310.sh'
[IO.File]::WriteAllText($remotePath, ($remote -replace "`r`n", "`n" -replace "`r", "`n"), [Text.UTF8Encoding]::new($false))
scp -i $Key -o StrictHostKeyChecking=accept-new $remotePath "${HostName}:/tmp/remote_publish_310.sh"
ssh -i $Key -o StrictHostKeyChecking=accept-new $HostName "bash /tmp/remote_publish_310.sh" | Tee-Object $pubLog
Set-Content (Join-Path $Evidence 'FULL_STAMP.txt') $FullStamp -Encoding utf8

$liveJs = Join-Path $env:TEMP 'hub_live_main_310.js'
Invoke-WebRequest 'https://fleaber.pt/fleahub/main.dart.js' -OutFile $liveJs -UseBasicParsing
& powershell -NoProfile -File (Join-Path $Report 'delivery_gate_prod.ps1') `
  -ArtifactPath $liveJs -ArtifactKind hub-js -EvidenceDir $Evidence -SkipFlutterTest
if ($LASTEXITCODE -ne 0) { throw "LIVE_HUB_GATE_FAIL — stop; do not claim prod network OK" }

$liveVer = Invoke-RestMethod 'https://fleaber.pt/fleahub/version.json'
($liveVer | ConvertTo-Json -Compress) | Set-Content (Join-Path $Provas 'hub_live_version_after_310.json') -Encoding utf8
Write-Host "HUB_PUBLISH_DONE $FullStamp"

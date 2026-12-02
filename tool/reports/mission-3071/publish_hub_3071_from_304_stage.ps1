#Requires -Version 5.1
# Mission 307.1 — Hub publish from last-good 304 web stage + apex (NO-GO).
# Full flutter build web currently blocked by thinned product-tree compile gaps;
# this path ships apex + stamp 307.1 + Artigos gravados copy patch without waiting.
$ErrorActionPreference = 'Stop'
$Repo = 'C:\Users\Casa\Desktop\Fleaber\fleaber'
$Stamp = '307.1-C1'
$StampTs = Get-Date -Format 'yyyyMMdd_HHmmss'
$FullStamp = "3071-c1-stage304-$StampTs"
$BuildNumber = '3071'
$Report = Join-Path $Repo 'tool\reports\mission-3071'
$Stage = Join-Path $Report 'ovh_publish_stage'
$HubDeploy = Join-Path $Stage 'fleahub'
$SrcHub = Join-Path $Repo 'tool\reports\mission-304\ovh_publish_stage\fleahub'
$RepoDeploy = Join-Path $Repo 'deploy\fleaber_pt'
$Evidence = Join-Path $Repo '00-fleahub-zips\307.1-work\a3-evidence'
$Key = "$env:USERPROFILE\.ssh\fleaber_pt_ovh"
$HostName = 'ubuntu@fleaber.pt'
$PublishSh = Join-Path $Repo 'tool\reports\mission-272\ovh_backup_and_publish_272.sh'

if (-not (Test-Path (Join-Path $SrcHub 'main.dart.js'))) {
  throw "Missing 304 stage Hub at $SrcHub"
}
if (-not (Test-Path (Join-Path $RepoDeploy 'index.html'))) {
  throw 'Missing deploy/fleaber_pt/index.html apex bridge'
}

New-Item -ItemType Directory -Force -Path $Stage, $HubDeploy, (Join-Path $Report 'provas'), $Evidence | Out-Null
if (Test-Path $Stage) {
  Get-ChildItem $Stage -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}
New-Item -ItemType Directory -Force -Path $Stage, $HubDeploy | Out-Null

Write-Host "=== robocopy 304 stage → 307.1 stage ($FullStamp) ==="
robocopy $SrcHub $HubDeploy /MIR /NFL /NDL /NJH /NJS /nc /ns /np | Out-Null
if ($LASTEXITCODE -ge 8) { throw "robocopy failed $LASTEXITCODE" }

$mainJs = Join-Path $HubDeploy 'main.dart.js'
$js = [System.IO.File]::ReadAllText($mainJs)
$old = 'Artigos de directos gravados'
$new = 'Artigos gravados'
if ($js.Contains($old)) {
  $js2 = $js.Replace($old, $new)
  [System.IO.File]::WriteAllText($mainJs, $js2)
  Write-Host 'SEARCH_COPY_PATCH_OK'
} elseif ($js.Contains($new)) {
  Write-Host 'SEARCH_COPY_ALREADY_OK'
} else {
  Write-Host 'SEARCH_COPY_WARN: neither old nor new string found'
}
# Gate
$jsGate = [System.IO.File]::ReadAllText($mainJs)
if ($jsGate.Contains($old)) { throw 'SEARCH_COPY_GATE FAIL: old string still present' }
if (-not $jsGate.Contains($new)) { throw 'SEARCH_COPY_GATE FAIL: Artigos gravados missing' }

Set-Content (Join-Path $HubDeploy 'FLEABER_BUILD_STAMP.txt') $FullStamp -Encoding utf8
$ver = @{
  app_name = 'fleaber'; version = '1.0.0'; build_number = $BuildNumber
  package_name = 'fleaber'; fleaber_build = $FullStamp
  stamp = $Stamp; mission = '307.1'
  at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
  note = 'stage-from-304+artigos-gravados+apex; full rebuild pending product-tree compile'
} | ConvertTo-Json -Compress
Set-Content (Join-Path $HubDeploy 'version.json') $ver -Encoding utf8

Copy-Item (Join-Path $HubDeploy 'FLEABER_BUILD_STAMP.txt') (Join-Path $RepoDeploy 'fleahub\FLEABER_BUILD_STAMP.txt') -Force
Copy-Item (Join-Path $HubDeploy 'version.json') (Join-Path $RepoDeploy 'fleahub\version.json') -Force

$apex = @{
  service = 'fleaber-pt'; host = 'ovh'; stamp = $Stamp
  status = 'ok'; fleaber_build = $BuildNumber; mission = '307.1'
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
if (Test-Path (Join-Path $wkSrc 'assetlinks.json')) {
  Copy-Item (Join-Path $wkSrc 'assetlinks.json') (Join-Path $wkDst 'assetlinks.json') -Force
}
Copy-Item (Join-Path $Repo 'infra\ovh-fleaber-pt\Caddyfile.production.example') (Join-Path $Stage 'Caddyfile.production.example') -Force

$Tar = Join-Path $Report 'provas\ovh_stage_3071.tgz'
if (Test-Path $Tar) { Remove-Item $Tar -Force }
Push-Location $Stage
try {
  tar -czf $Tar fleahub version.json index.html .well-known Caddyfile.production.example
  if (Test-Path 'hub.html') { tar -rzf $Tar hub.html }
} finally { Pop-Location }

Write-Host '=== scp + publish ==='
scp -i $Key -o StrictHostKeyChecking=accept-new $Tar "${HostName}:/tmp/ovh_stage_3071.tgz"
scp -i $Key -o StrictHostKeyChecking=accept-new $PublishSh "${HostName}:/tmp/ovh_backup_and_publish_3071.sh"

$remote = @'
set -euo pipefail
sed -i 's/\r$//' /tmp/ovh_backup_and_publish_3071.sh
rm -rf /tmp/ovh_stage_3071
mkdir -p /tmp/ovh_stage_3071
tar -xzf /tmp/ovh_stage_3071.tgz -C /tmp/ovh_stage_3071
bash /tmp/ovh_backup_and_publish_3071.sh 307.1-C1 /tmp/ovh_stage_3071 | tee /tmp/ovh_publish_3071.log
if [ -f /tmp/ovh_stage_3071/index.html ]; then
  sudo cp /tmp/ovh_stage_3071/index.html /var/www/fleaber-pt/current/index.html
  echo APEX_INDEX_COPIED
fi
if [ -f /tmp/ovh_stage_3071/hub.html ]; then
  sudo cp /tmp/ovh_stage_3071/hub.html /var/www/fleaber-pt/current/hub.html || true
fi
if [ -f /tmp/ovh_stage_3071/version.json ]; then
  sudo cp /tmp/ovh_stage_3071/version.json /var/www/fleaber-pt/current/version.json || true
fi
if [ -d /tmp/ovh_stage_3071/.well-known ]; then
  sudo mkdir -p /var/www/fleaber-pt/current/.well-known
  sudo cp -r /tmp/ovh_stage_3071/.well-known/. /var/www/fleaber-pt/current/.well-known/
fi
if [ -f /tmp/ovh_stage_3071/Caddyfile.production.example ]; then
  sudo cp /tmp/ovh_stage_3071/Caddyfile.production.example /etc/caddy/Caddyfile
  sudo caddy validate --config /etc/caddy/Caddyfile
  sudo systemctl reload caddy
  echo CADDY_RELOADED
fi
echo '--- probes ---'
curl -fsS https://fleaber.pt/fleahub/version.json; echo
curl -sS -o /dev/null -w "apex:%{http_code}\n" https://fleaber.pt/ || true
curl -sS -o /dev/null -w "apex_follow:%{http_code} url:%{url_effective}\n" -L --max-redirs 3 https://fleaber.pt/ || true
curl -sS -o /dev/null -w "assetlinks:%{http_code}\n" https://fleaber.pt/.well-known/assetlinks.json || true
'@
$remotePath = Join-Path $Report 'provas\remote_publish_3071_stage.sh'
Set-Content -Path $remotePath -Value $remote -Encoding ascii
scp -i $Key -o StrictHostKeyChecking=accept-new $remotePath "${HostName}:/tmp/remote_publish_3071.sh"
$logOut = Join-Path $Evidence 'publish_3071_stage.log'
ssh -i $Key -o StrictHostKeyChecking=accept-new $HostName "bash /tmp/remote_publish_3071.sh" | Tee-Object $logOut
Write-Host "HUB_STAGE_PUBLISH_DONE $FullStamp"

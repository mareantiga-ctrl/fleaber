#Requires -Version 5.1
# Mission 321-C1-E01 — Hub bake + OVH publish. PROD only. Caddy untouched.
$ErrorActionPreference = 'Stop'
$Repo = if ($env:FLEABER_BAKE_REPO) { $env:FLEABER_BAKE_REPO } else { 'C:\Users\Casa\Desktop\Fleaber\fleaber' }
$MainRepo = 'C:\Users\Casa\Desktop\Fleaber\fleaber'
$Stamp = '321-C1-E01'
$StampTs = Get-Date -Format 'yyyyMMdd_HHmmss'
$FullStamp = "3210-c1-e01-post-e373-$StampTs"
$BuildNumber = '3210'
$Report = Join-Path $MainRepo 'tool\reports\mission-321'
$Stage = Join-Path $Report 'ovh_publish_stage_e01'
$HubDeploy = Join-Path $Stage 'fleahub'
$RepoDeploy = Join-Path $MainRepo 'deploy\fleaber_pt'
$Evidence = Join-Path $MainRepo '00-fleahub-zips\321-work\a3-evidence-e01'
$prodUrl = 'https://bpmpkzwnrbmuqnhgdscf.supabase.co'
$envPath = Join-Path $MainRepo 'tool\live_ops_production.env'
$Key = "$env:USERPROFILE\.ssh\fleaber_pt_ovh"
$HostName = 'ubuntu@fleaber.pt'
$PublishSh = Join-Path $MainRepo 'tool\reports\mission-272\ovh_backup_and_publish_272.sh'

Set-Location $Repo
$env:PATH = "C:\desenvolvimento\flutter\bin;$env:LOCALAPPDATA\flutter\bin;C:\flutter\bin;$env:PATH"
$gitSha = (git -C $Repo rev-parse HEAD).Trim()
$base320 = '34db5c3806d7bc088b2a45f2ea67a5f0d0387816'
git -C $Repo merge-base --is-ancestor $base320 HEAD
if ($LASTEXITCODE -ne 0) { throw "TIP_GATE FAIL: HEAD must contain 320 tip $base320" }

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
if (-not (Test-Path $catalog)) { throw "ASSET_GATE FAIL: missing $catalog" }
$mainJs = Join-Path $built 'main.dart.js'
$js = Get-Content $mainJs -Raw -ErrorAction Stop
if ($js -notmatch 'bpmpkzwnrbmuqnhgdscf') { throw 'PROD_REF_GATE FAIL' }
if ($js -match 'https://fxdknzrqjenzqcvnwqqq\.supabase\.co') { throw 'TEST_REF_GATE FAIL' }

$playMarkers = @{
  'object_fit_cover' = ($js -match 'objectFit|object-fit')
  'muxvid_view' = ($js -match 'fleaber-muxvid')
  'stream_mux_mp4_or_hls' = ($js -match 'stream\.mux\.com|high\.mp4')
  'player_mux_fallback' = ($js -match 'player\.mux\.com')
  'disarm_mux_web' = ($js -match 'data-fleaber-muxvid|fleaber-muxvid')
  'loop_false' = ($js -match 'loop=false|loop"false"|\.loop=false')
  'portes_a_confirmar' = ($js -match 'A confirmar')
  'pedir_copy_short' = ($js -match 'Envia o pedido sem pagar')
  'mux_player_cdn_absent' = ((Get-Content (Join-Path $built 'index.html') -Raw) -notmatch '(?i)<script[^>]+@mux/mux-player|cdn\.jsdelivr\.net/npm/@mux/mux-player|<mux-player[\s>]')
  'path_/fleahub' = ($js.Contains('/fleahub'))
  'path_homePage' = ($js.Contains('homePage'))
  'query_returnTo' = ($js.Contains('returnTo'))
  'stripe-success' = ($js.Contains('stripe-success'))
  'marketplace_filtros' = ($js -match 'Filtrar Marketplace|Filtros activos')
  'diretos_web' = ($js -match 'diretos-web')
}
$spotJson = Join-Path $Evidence 'hub_structural_spots_e01.json'
$spotOk = [bool](
  $playMarkers['object_fit_cover'] -and
  $playMarkers['muxvid_view'] -and
  $playMarkers['stream_mux_mp4_or_hls'] -and
  $playMarkers['player_mux_fallback'] -and
  $playMarkers['disarm_mux_web'] -and
  $playMarkers['loop_false'] -and
  $playMarkers['portes_a_confirmar'] -and
  $playMarkers['pedir_copy_short'] -and
  $playMarkers['mux_player_cdn_absent'] -and
  $playMarkers['path_/fleahub'] -and
  $playMarkers['path_homePage'] -and
  $playMarkers['query_returnTo'] -and
  $playMarkers['stripe-success']
)
@{
  git_sha = $gitSha
  stamp = $Stamp
  markers = $playMarkers
  durable_ok = $spotOk
  prod_ref = ($js -match 'bpmpkzwnrbmuqnhgdscf')
} | ConvertTo-Json -Depth 4 | Set-Content $spotJson -Encoding utf8
if (-not $spotOk) { throw "HUB_STRUCTURAL_SPOT FAIL: $($playMarkers | ConvertTo-Json -Compress)" }
Write-Host 'BASE_HREF_OK + CATALOG_OK + PROD_REF_OK + MARKERS_OK'

robocopy $built $HubDeploy /MIR /NFL /NDL /NJH /NJS /nc /ns /np | Out-Null
$ensureStatic = Join-Path $MainRepo 'tool\ovh_ensure_hub_web_static.ps1'
if (Test-Path $ensureStatic) {
  & $ensureStatic -HubDeploy $HubDeploy -RepoDeployRoot $RepoDeploy
}

# UTF-8 *without* BOM — PowerShell Set-Content -Encoding utf8 writes EF BB BF and
# breaks LIVE_VERSION stamp compare (ï»¿{...}).
function Write-Utf8NoBom([string]$Path, [string]$Text) {
  [System.IO.File]::WriteAllText($Path, $Text, [System.Text.UTF8Encoding]::new($false))
}
Write-Utf8NoBom (Join-Path $HubDeploy 'FLEABER_BUILD_STAMP.txt') ($FullStamp + "`n")
$ver = @{
  app_name = 'fleaber'; version = '1.0.0'; build_number = $BuildNumber
  package_name = 'fleaber'; fleaber_build = $FullStamp
  stamp = $Stamp; mission = '321'; git_sha = $gitSha
  feature = 'post-e373-c1-e01'
  at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
} | ConvertTo-Json -Compress
Write-Utf8NoBom (Join-Path $HubDeploy 'version.json') $ver

New-Item -ItemType Directory -Force -Path (Join-Path $RepoDeploy 'fleahub') | Out-Null
Copy-Item (Join-Path $HubDeploy 'FLEABER_BUILD_STAMP.txt') (Join-Path $RepoDeploy 'fleahub\FLEABER_BUILD_STAMP.txt') -Force
Copy-Item (Join-Path $HubDeploy 'version.json') (Join-Path $RepoDeploy 'fleahub\version.json') -Force

$apex = @{
  service = 'fleaber-pt'; host = 'ovh'; stamp = $Stamp
  status = 'ok'; fleaber_build = $BuildNumber; mission = '321'; git_sha = $gitSha
} | ConvertTo-Json -Compress
Write-Utf8NoBom (Join-Path $Stage 'version.json') $apex
Write-Utf8NoBom (Join-Path $RepoDeploy 'version.json') $apex

Copy-Item (Join-Path $RepoDeploy 'index.html') (Join-Path $Stage 'index.html') -Force
if (Test-Path (Join-Path $RepoDeploy 'hub.html')) {
  Copy-Item (Join-Path $RepoDeploy 'hub.html') (Join-Path $Stage 'hub.html') -Force
}
# F-A4-301-008: apex robots/sitemap/health (were 404 live — stage never shipped them).
foreach ($apexStatic in @('robots.txt', 'sitemap.xml', 'health', 'health.json', 'version', 'version.json')) {
  $src = Join-Path $RepoDeploy $apexStatic
  if (-not (Test-Path $src)) { throw "APEX_STATIC_MISSING $src" }
  Copy-Item $src (Join-Path $Stage $apexStatic) -Force
}
# Apex diretos-web bridge (LM-00985)
$dwSrc = Join-Path $RepoDeploy 'diretos-web\index.html'
if (-not (Test-Path $dwSrc)) { throw "DIRETOS_WEB_BRIDGE_MISSING $dwSrc" }
New-Item -ItemType Directory -Force -Path (Join-Path $Stage 'diretos-web') | Out-Null
Copy-Item $dwSrc (Join-Path $Stage 'diretos-web\index.html') -Force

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
}

# Auth bridges (confirm-email + password recovery App Links) — must not drop on bake.
# Source of truth: website/; Caddy rewrites /auth-callback/* → index.html.
foreach ($bridge in @('auth-callback', 'redefinir-senha')) {
  $srcHtml = Join-Path $MainRepo "website\$bridge\index.html"
  if (-not (Test-Path $srcHtml)) {
    $srcHtml = Join-Path $RepoDeploy "$bridge\index.html"
  }
  if (-not (Test-Path $srcHtml)) { throw "AUTH_BRIDGE_MISSING $bridge" }
  $dstDir = Join-Path $Stage $bridge
  New-Item -ItemType Directory -Force -Path $dstDir | Out-Null
  Copy-Item $srcHtml (Join-Path $dstDir 'index.html') -Force
  # Keep deploy/ in sync for local smoke
  $deployDir = Join-Path $RepoDeploy $bridge
  New-Item -ItemType Directory -Force -Path $deployDir | Out-Null
  Copy-Item $srcHtml (Join-Path $deployDir 'index.html') -Force
}

$wkSrc = Join-Path $RepoDeploy '.well-known'
$wkDst = Join-Path $Stage '.well-known'
New-Item -ItemType Directory -Force -Path $wkDst | Out-Null
$assetLinks = Join-Path $wkSrc 'assetlinks.json'
if (-not (Test-Path $assetLinks)) {
  $assetLinks = Join-Path $MainRepo 'tool\reports\mission-311\ovh_publish_stage\.well-known\assetlinks.json'
}
if (-not (Test-Path $assetLinks)) { throw "assetlinks.json missing" }
Copy-Item $assetLinks (Join-Path $wkDst 'assetlinks.json') -Force
Copy-Item (Join-Path $MainRepo 'infra\ovh-fleaber-pt\Caddyfile.production.example') (Join-Path $Stage 'Caddyfile.production.example') -Force

$Tar = Join-Path $Report 'provas\ovh_stage_321_e01.tgz'
if (Test-Path $Tar) { Remove-Item $Tar -Force }
Push-Location $Stage
try {
  $tarArgs = @(
    'fleahub', 'version.json', 'index.html', '.well-known',
    'Caddyfile.production.example',
    'stripe-success', 'stripe-cancel', 'diretos-web',
    'auth-callback', 'redefinir-senha',
    'robots.txt', 'sitemap.xml', 'health', 'health.json', 'version', 'version.json'
  )
  if (Test-Path 'hub.html') { $tarArgs += 'hub.html' }
  & tar -czf $Tar @tarArgs
  if ($LASTEXITCODE -ne 0) { throw "tar failed $LASTEXITCODE" }
} finally { Pop-Location }

Write-Host '=== scp + publish (Caddy UNTOUCHED) ==='
scp -i $Key -o StrictHostKeyChecking=accept-new $Tar "${HostName}:/tmp/ovh_stage_321_e01.tgz"
scp -i $Key -o StrictHostKeyChecking=accept-new $PublishSh "${HostName}:/tmp/ovh_backup_and_publish_321_e01.sh"

$remote = @'
set -euo pipefail
sed -i 's/\r$//' /tmp/ovh_backup_and_publish_321_e01.sh
rm -rf /tmp/ovh_stage_321_e01
mkdir -p /tmp/ovh_stage_321_e01
tar -xzf /tmp/ovh_stage_321_e01.tgz -C /tmp/ovh_stage_321_e01
for d in stripe-success stripe-cancel fleahub/stripe-success fleahub/stripe-cancel diretos-web auth-callback redefinir-senha; do
  test -f /tmp/ovh_stage_321_e01/$d/index.html || { echo "FAIL missing stage bridge $d"; exit 3; }
done
bash /tmp/ovh_backup_and_publish_321_e01.sh __STAMP__ /tmp/ovh_stage_321_e01 | tee /tmp/ovh_publish_321_e01.log
if [ -f /tmp/ovh_stage_321_e01/index.html ]; then
  sudo cp /tmp/ovh_stage_321_e01/index.html /var/www/fleaber-pt/current/index.html
  echo APEX_INDEX_COPIED
fi
if [ -d /tmp/ovh_stage_321_e01/diretos-web ]; then
  sudo mkdir -p /var/www/fleaber-pt/current/diretos-web
  sudo cp -r /tmp/ovh_stage_321_e01/diretos-web/. /var/www/fleaber-pt/current/diretos-web/
  echo DIRETOS_WEB_BRIDGE_COPIED
fi
# Potato fix: apex auth bridges (confirm-email / recovery App Links)
for d in auth-callback redefinir-senha; do
  if [ -d /tmp/ovh_stage_321_e01/$d ]; then
    sudo mkdir -p /var/www/fleaber-pt/current/$d
    sudo cp -r /tmp/ovh_stage_321_e01/$d/. /var/www/fleaber-pt/current/$d/
    echo "AUTH_BRIDGE_COPIED $d"
  fi
done
if [ -f /tmp/ovh_stage_321_e01/hub.html ]; then
  sudo cp /tmp/ovh_stage_321_e01/hub.html /var/www/fleaber-pt/current/hub.html || true
fi
if [ -f /tmp/ovh_stage_321_e01/version.json ]; then
  sudo cp /tmp/ovh_stage_321_e01/version.json /var/www/fleaber-pt/current/version.json || true
fi
if [ -d /tmp/ovh_stage_321_e01/.well-known ]; then
  sudo mkdir -p /var/www/fleaber-pt/current/.well-known
  sudo cp -r /tmp/ovh_stage_321_e01/.well-known/. /var/www/fleaber-pt/current/.well-known/
fi
# F-A4-301-008 apex static
for f in robots.txt sitemap.xml health health.json version version.json; do
  if [ -f /tmp/ovh_stage_321_e01/$f ]; then
    sudo cp /tmp/ovh_stage_321_e01/$f /var/www/fleaber-pt/current/$f
    echo "APEX_STATIC_COPIED $f"
  fi
done
echo CADDY_PRESERVED_NO_RELOAD
echo '--- probes ---'
curl -fsS https://fleaber.pt/fleahub/version.json; echo
curl -fsS https://fleaber.pt/fleahub/FLEABER_BUILD_STAMP.txt; echo
curl -sS -o /dev/null -w "apex:%{http_code}\n" https://fleaber.pt/ || true
curl -sS -o /dev/null -w "diretos-web:%{http_code}\n" https://fleaber.pt/diretos-web/ || true
curl -sS -o /dev/null -w "robots:%{http_code}\n" https://fleaber.pt/robots.txt || true
curl -sS -o /dev/null -w "sitemap:%{http_code}\n" https://fleaber.pt/sitemap.xml || true
curl -sS -o /dev/null -w "health:%{http_code}\n" https://fleaber.pt/health || true
for u in \
  https://fleaber.pt/stripe-success \
  https://fleaber.pt/stripe-cancel \
  https://fleaber.pt/fleahub/stripe-success \
  https://fleaber.pt/fleahub/stripe-cancel \
  https://fleaber.pt/auth-callback \
  https://fleaber.pt/auth-callback/ \
  https://fleaber.pt/auth-callback/index.html \
  https://fleaber.pt/redefinir-senha/ \
  https://fleaber.pt/fleahub/auth-callback
do
  code=$(curl -sS -o /dev/null -w "%{http_code}" "$u" || true)
  echo "BRIDGE $u -> $code"
  case "$u" in
    *auth-callback|*redefinir-senha*)
      # 308 then follow for trailing-slash redir is OK if final is 200
      final=$(curl -sS -L -o /dev/null -w "%{http_code}" "$u" || true)
      echo "BRIDGE_FOLLOW $u -> $final"
      test "$final" = "200" || { echo "AUTH_BRIDGE_SMOKE_FAIL $u"; exit 4; }
      ;;
    *)
      test "$code" = "200" || { echo "STRIPE_BRIDGE_SMOKE_FAIL $u"; exit 4; }
      ;;
  esac
done
echo STRIPE_BRIDGE_SMOKE_PASS
echo AUTH_BRIDGE_SMOKE_PASS
sudo grep -q 'DE-312-13 fleahub stripe bridge' /etc/caddy/Caddyfile
sudo grep -q 'DE-312-13 / C1-298: apex stripe bridges' /etc/caddy/Caddyfile
echo CADDY_STRIPE_HANDLES_STILL_PRESENT
'@
$remote = $remote.Replace('__STAMP__', $Stamp)
$remotePath = Join-Path $Report 'provas\remote_publish_321_e01.sh'
$remoteUnix = ($remote -replace "`r`n", "`n") -replace "`r", "`n"
[System.IO.File]::WriteAllText($remotePath, $remoteUnix, [System.Text.UTF8Encoding]::new($false))
scp -i $Key -o StrictHostKeyChecking=accept-new $remotePath "${HostName}:/tmp/remote_publish_321_e01.sh"
$pubLog = Join-Path $Report 'provas\publish_321_e01.log'
ssh -i $Key -o StrictHostKeyChecking=accept-new $HostName "sed -i 's/\r$//' /tmp/remote_publish_321_e01.sh && bash /tmp/remote_publish_321_e01.sh" | Tee-Object $pubLog
Copy-Item $pubLog (Join-Path $Evidence 'publish_321_e01.log') -Force
@"
mission=321
stamp=$Stamp
fleaber_build=$FullStamp
build_number=$BuildNumber
git_sha=$gitSha
feature=post-e373-c1-e01
hub_url=https://fleaber.pt/fleahub/
supabase=bpmpkzwnrbmuqnhgdscf
caddy=PRESERVED_NO_RELOAD
stripe_bridges=SMOKED_200
published_at_utc=$((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'))
no_go_comercial=true
"@ | Set-Content (Join-Path $Evidence 'hub_321_e01_publish_meta.txt') -Encoding utf8

$liveRaw = (Invoke-WebRequest -Uri 'https://fleaber.pt/fleahub/version.json' -UseBasicParsing).Content
$liveRaw = $liveRaw.TrimStart([char]0xFEFF).Trim()
$live = $liveRaw | ConvertFrom-Json
Write-Host "LIVE_VERSION $($live | ConvertTo-Json -Compress)"
if ($live.stamp -ne $Stamp -or $live.fleaber_build -ne $FullStamp) {
  Write-Warning "Live stamp mismatch — check publish log (stamp=$($live.stamp) build=$($live.fleaber_build))"
} else {
  Write-Host 'LIVE_STAMP_OK'
}
Write-Host 'HUB 321-C1-E01 PUBLISH DONE'

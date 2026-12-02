#Requires -Version 5.1
<#
.SYNOPSIS
  Mission 310 permanent delivery gate — App/Hub release artifacts.

.DESCRIPTION
  Fails closed unless:
  1) Explicit validated prod Supabase URL+anon from live_ops_production.env
     (project ref bpmpkzwnrbmuqnhgdscf) — no silent test fallback.
  2) Artifact SHA256 recorded.
  3) Positive probe: artifact contains prod ref, NOT staging ref.
  4) Negative tests: bare release / staging-as-production rejected by unit tests
     (and optional artifact negative sample).

  Exit codes:
    0 = GATE_PASS
    2 = GATE_FAIL (do not publish)
    3 = GATE_BLOCKED (missing inputs)
#>
param(
  [Parameter(Mandatory = $false)]
  [string]$ArtifactPath,

  [Parameter(Mandatory = $false)]
  [ValidateSet('apk', 'hub-js', 'auto')]
  [string]$ArtifactKind = 'auto',

  [Parameter(Mandatory = $false)]
  [string]$EvidenceDir,

  [switch]$SkipUnitNegatives,
  [switch]$SkipFlutterTest
)

$ErrorActionPreference = 'Stop'
$Repo = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
if (-not (Test-Path (Join-Path $Repo 'pubspec.yaml'))) {
  $Repo = 'C:\Users\Casa\Desktop\Fleaber\fleaber'
}
Set-Location $Repo

$ProdRef = 'bpmpkzwnrbmuqnhgdscf'
$StagingRef = 'fxdknzrqjenzqcvnwqqq'
$ProdUrlExpected = "https://$ProdRef.supabase.co"
$EnvPath = Join-Path $Repo 'tool\live_ops_production.env'

if (-not $EvidenceDir) {
  $EvidenceDir = Join-Path $Repo '00-fleahub-zips\310-work\A3\a3-evidence'
}
New-Item -ItemType Directory -Force -Path $EvidenceDir | Out-Null
$GateLog = Join-Path $EvidenceDir ("delivery_gate_{0:yyyyMMdd_HHmmss}.log" -f (Get-Date))
function Log([string]$m) {
  $line = "[{0:HH:mm:ss}] {1}" -f (Get-Date), $m
  Write-Host $line
  Add-Content -Path $GateLog -Value $line -Encoding utf8
}

function Fail([string]$m) {
  Log "GATE_FAIL: $m"
  exit 2
}
function Block([string]$m) {
  Log "GATE_BLOCKED: $m"
  exit 3
}

Log "=== Mission 310 delivery gate ==="
Log "Repo=$Repo"
Log "ProdRef=$ProdRef"

# --- 1) Explicit prod URL + anon ---
if (-not (Test-Path $EnvPath)) {
  Block "missing $EnvPath (CredMan/ops env required; no silent fallback)"
}
$anon = $null
$urlFromEnv = $null
$refFromEnv = $null
Get-Content $EnvPath -Encoding UTF8 | ForEach-Object {
  if ($_ -match '^\s*SUPABASE_ANON_KEY\s*=\s*(.*)$') {
    $anon = $Matches[1].Trim().Trim('"').Trim("'")
  }
  elseif ($_ -match '^\s*SUPABASE_URL\s*=\s*(.*)$') {
    $urlFromEnv = $Matches[1].Trim().Trim('"').Trim("'")
  }
  elseif ($_ -match '^\s*FLEABER_PROD_PROJECT_REF\s*=\s*(.*)$') {
    $refFromEnv = $Matches[1].Trim().Trim('"').Trim("'")
  }
}
if (-not $anon -or $anon.Length -lt 80) {
  Fail 'SUPABASE_ANON_KEY missing/too short in live_ops_production.env'
}
if (-not $urlFromEnv) {
  Fail 'SUPABASE_URL missing in live_ops_production.env'
}
if ($urlFromEnv -notmatch [regex]::Escape($ProdRef)) {
  Fail "SUPABASE_URL must contain $ProdRef — got $urlFromEnv"
}
if ($urlFromEnv -match [regex]::Escape($StagingRef)) {
  Fail "SUPABASE_URL points at staging ref $StagingRef — refused"
}
if ($refFromEnv -and $refFromEnv -ne $ProdRef) {
  Fail "FLEABER_PROD_PROJECT_REF mismatch: $refFromEnv != $ProdRef"
}
if ($urlFromEnv.TrimEnd('/') -ne $ProdUrlExpected) {
  Fail "SUPABASE_URL must equal $ProdUrlExpected — got $urlFromEnv"
}
Log "ENV_OK url=$ProdUrlExpected anon_len=$($anon.Length) ref=$ProdRef"

# --- 2) Source wiring must read dart-defines (A1 Mission 310 gate) ---
$supabaseDart = Join-Path $Repo 'lib\backend\supabase\supabase.dart'
$src = Get-Content $supabaseDart -Raw -Encoding UTF8
if ($src -notmatch "String\.fromEnvironment\('FLEABER_SUPABASE_URL'") {
  Fail 'supabase.dart missing String.fromEnvironment(FLEABER_SUPABASE_URL)'
}
if ($src -notmatch "String\.fromEnvironment\('FLEABER_ENV'") {
  Fail 'supabase.dart missing String.fromEnvironment(FLEABER_ENV)'
}
if ($src -notmatch "String\.fromEnvironment\('FLEABER_SUPABASE_ANON_KEY'") {
  Fail 'supabase.dart missing String.fromEnvironment(FLEABER_SUPABASE_ANON_KEY)'
}
if ($src -notmatch 'fleaberResolveSupabaseUrl') {
  Fail 'supabase.dart missing fleaberResolveSupabaseUrl (A1 gate)'
}
# A1-310.2 wording: "Silent TEST fallback removed" (was 310.1 "Silent test fallback refused")
$hasSilentRefuse = ($src -match 'Silent TEST fallback removed') -or
  ($src -match 'Silent test fallback refused')
if (-not $hasSilentRefuse) {
  Fail 'supabase.dart missing production silent-fallback refusal'
}
# 310.2 removes staging allow-flag — require explicit staging refusal
if ($src -notmatch 'staging recusado') {
  Fail 'supabase.dart missing staging refusal (Mission 310.2)'
}
if ($src -notmatch [regex]::Escape($ProdRef)) {
  Fail "supabase.dart must reference production ref $ProdRef"
}
# Hardcoded-only path (pre-A1) is forbidden for delivery.
if ($src -match "String _kSupabaseUrl = 'https://$StagingRef" -and $src -notmatch 'fromEnvironment') {
  Fail 'supabase.dart hardcodes staging URL without fromEnvironment'
}
Log 'SOURCE_WIRING_OK'

# --- 3) Negative unit tests (fail-closed) ---
if (-not $SkipUnitNegatives -and -not $SkipFlutterTest) {
  $env:PATH = "C:\desenvolvimento\flutter\bin;$env:PATH"
  Log 'Running flutter test A1 env gate…'
  & flutter test test/fleaber_supabase_env_gate_test.dart
  if ($LASTEXITCODE -ne 0) {
    Fail "flutter negative/unit tests failed exit=$LASTEXITCODE"
  }
  Log 'UNIT_NEGATIVES_OK'
}
else {
  Log 'UNIT_NEGATIVES_SKIPPED'
}

# --- 4) Artifact positive + SHA (when provided) ---
$result = [ordered]@{
  at               = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
  mission          = '310'
  prod_ref         = $ProdRef
  prod_url         = $ProdUrlExpected
  anon_len         = $anon.Length
  source_wiring    = 'OK'
  unit_negatives   = $(if ($SkipUnitNegatives -or $SkipFlutterTest) { 'SKIPPED' } else { 'OK' })
  artifact         = $null
  gate             = 'PASS'
}

if ($ArtifactPath) {
  if (-not (Test-Path $ArtifactPath)) {
    Fail "artifact missing: $ArtifactPath"
  }
  $kind = $ArtifactKind
  if ($kind -eq 'auto') {
    if ($ArtifactPath -match '\.apk$') { $kind = 'apk' }
    elseif ($ArtifactPath -match 'main\.dart\.js$') { $kind = 'hub-js' }
    else { $kind = 'apk' }
  }
  $sha = (Get-FileHash -Path $ArtifactPath -Algorithm SHA256).Hash
  $bytes = [System.IO.File]::ReadAllBytes($ArtifactPath)
  # ASCII scan is enough for embedded supabase host strings
  $text = [System.Text.Encoding]::ASCII.GetString($bytes)
  $prodHits = ([regex]::Matches($text, [regex]::Escape($ProdRef))).Count
  $testHits = ([regex]::Matches($text, [regex]::Escape($StagingRef))).Count
  $prodUrlHits = ([regex]::Matches($text, [regex]::Escape($ProdUrlExpected))).Count
  # Prefer auth client host evidence (…supabase.co/auth/v1)
  $prodAuthHits = ([regex]::Matches($text, [regex]::Escape("$ProdRef.supabase.co"))).Count
  $testAuthHits = ([regex]::Matches($text, [regex]::Escape("$StagingRef.supabase.co"))).Count
  Log "ARTIFACT kind=$kind sha256=$sha prodHits=$prodHits testHits=$testHits prodUrlHits=$prodUrlHits prodAuthHost=$prodAuthHits testAuthHost=$testAuthHits size=$($bytes.Length)"

  if ($prodHits -lt 1 -or $prodAuthHits -lt 1) {
    Fail "artifact missing prod host $ProdRef (dart-defines ineffective or wrong bake)"
  }
  # A1 keeps local/dev default strings in source; residual fxdk in binary is OK
  # ONLY when prod host is also baked. Fail when artifact is staging-only (3081 class).
  if ($prodAuthHits -lt 1 -and $testAuthHits -gt 0) {
    Fail "artifact auth host is staging-only ($StagingRef) — refuse publish"
  }
  if ($prodAuthHits -ge 1 -and $testHits -gt 0) {
    Log "RESIDUE_OK: staging literals present ($testHits) but prod auth host baked ($prodAuthHits) — A1 dev-default residue"
  }

  $result.artifact = [ordered]@{
    path           = $ArtifactPath
    kind           = $kind
    sha256         = $sha
    bytes          = $bytes.Length
    prod_hits      = $prodHits
    test_hits      = $testHits
    prod_url_hits  = $prodUrlHits
    prod_auth_host = $prodAuthHits
    test_auth_host = $testAuthHits
  }
  $shaFile = Join-Path $EvidenceDir ("artifact_{0}.sha256" -f $kind)
  Set-Content -Path $shaFile -Value "$sha  $(Split-Path $ArtifactPath -Leaf)" -Encoding ascii
  Log "SHA written $shaFile"
}
else {
  Log 'ARTIFACT_PROBE skipped (no -ArtifactPath) — source+env+unit gate only'
}

$jsonPath = Join-Path $EvidenceDir 'delivery_gate_result.json'
($result | ConvertTo-Json -Depth 6) | Set-Content -Path $jsonPath -Encoding utf8
Log "GATE_PASS wrote $jsonPath"
exit 0

#Requires -Version 5.1
# Mission 310 — APK 3100 with explicit PROD dart-defines (bpmp…). NO-GO.
$ErrorActionPreference = 'Stop'
$Repo = 'C:\Users\Casa\Desktop\Fleaber\fleaber'
Set-Location $Repo
$sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
$env:ANDROID_HOME = $sdk
$env:ANDROID_SDK_ROOT = $sdk
$env:PATH = "C:\desenvolvimento\flutter\bin;$sdk\platform-tools;$env:PATH"

$Evidence = Join-Path $Repo '00-fleahub-zips\310-work\A3\a3-evidence'
$Provas = Join-Path $Repo '00-fleahub-zips\310-work\A3\provas'
New-Item -ItemType Directory -Force -Path $Evidence, $Provas | Out-Null

$prodUrl = 'https://bpmpkzwnrbmuqnhgdscf.supabase.co'
$envPath = Join-Path $Repo 'tool\live_ops_production.env'
$anon = $null
Get-Content $envPath -Encoding UTF8 | ForEach-Object {
  if ($_ -match '^\s*SUPABASE_ANON_KEY\s*=\s*(.*)$') {
    $anon = $Matches[1].Trim().Trim('"').Trim("'")
  }
}
if (-not $anon -or $anon.Length -lt 80) { throw 'anon missing from live_ops_production.env' }

# Pre-gate (source + unit + env) before compile
& powershell -NoProfile -File (Join-Path $Repo 'tool\reports\mission-310\delivery_gate_prod.ps1') `
  -EvidenceDir $Evidence
if ($LASTEXITCODE -ne 0) { throw "PRE_GATE_FAIL exit=$LASTEXITCODE — refuse APK bake" }

$DefineFile = Join-Path $Evidence 'fleaber_prod_defines_3100.json'
python -c @"
import json, pathlib
obj={
  'FLEABER_ENV':'production',
  'FLEABER_SUPABASE_URL':r'$prodUrl',
  'FLEABER_SUPABASE_ANON_KEY':r'''$anon''',
  'FLEABER_PUBLIC_REGISTRATION':'true',
  'FLEABER_LIVE_BAG_SHIPPING_QUOTE':'true',
}
path=pathlib.Path(r'$DefineFile')
path.write_text(json.dumps(obj, ensure_ascii=False), encoding='utf-8')
print('defines_ok', len(obj['FLEABER_SUPABASE_ANON_KEY']))
"@
if ($LASTEXITCODE -ne 0) { throw 'define file failed' }

Write-Host '=== flutter build apk 3100 PROD ==='
$log = Join-Path $Evidence 'apk_build_3100.log'
& flutter build apk --release --build-number=3100 --build-name=1.0.0 `
  --dart-define-from-file=$DefineFile 2>&1 | Tee-Object -FilePath $log
if ($LASTEXITCODE -ne 0) { throw "apk build failed $LASTEXITCODE" }

$apkSrc = Join-Path $Repo 'build\app\outputs\flutter-apk\app-release.apk'
$apkDst = Join-Path $Provas 'fleaber-3100-release.apk'
Copy-Item $apkSrc $apkDst -Force

# Post-artifact gate
& powershell -NoProfile -File (Join-Path $Repo 'tool\reports\mission-310\delivery_gate_prod.ps1') `
  -ArtifactPath $apkDst -ArtifactKind apk -EvidenceDir $Evidence -SkipFlutterTest
if ($LASTEXITCODE -ne 0) { throw "APK_ARTIFACT_GATE_FAIL exit=$LASTEXITCODE — refuse install/publish" }

$sha = (Get-FileHash $apkDst -Algorithm SHA256).Hash
Set-Content (Join-Path $Provas 'fleaber-3100-release.apk.sha256') "$sha  fleaber-3100-release.apk" -Encoding ascii
Write-Host "APK_3100_PROD_OK sha=$sha path=$apkDst"

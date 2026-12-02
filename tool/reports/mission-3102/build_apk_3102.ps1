#Requires -Version 5.1
# Mission 310.2 — APK 3102 with explicit PROD dart-defines (bpmp…). NO-GO.
# Worktree only: C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a3-3102
$ErrorActionPreference = 'Stop'
$Repo = 'C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a3-3102'
$EvidenceRoot = 'C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\310.2-work'
Set-Location $Repo
$sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
$env:ANDROID_HOME = $sdk
$env:ANDROID_SDK_ROOT = $sdk
$env:PATH = "C:\desenvolvimento\flutter\bin;$sdk\platform-tools;$env:PATH"

$Evidence = Join-Path $EvidenceRoot 'A3\a3-evidence'
$Provas = Join-Path $EvidenceRoot 'A3\provas'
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

& powershell -NoProfile -File (Join-Path $Repo 'tool\reports\mission-310\delivery_gate_prod.ps1') `
  -EvidenceDir $Evidence
if ($LASTEXITCODE -ne 0) { throw "PRE_GATE_FAIL exit=$LASTEXITCODE — refuse APK bake" }

$DefineFile = Join-Path $Evidence 'fleaber_prod_defines_3102.json'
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

Write-Host '=== flutter build apk 3102 PROD ==='
$log = Join-Path $Evidence 'apk_build_3102.log'
$prevEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
& flutter build apk --release --build-number=3102 --build-name=1.0.0 `
  --dart-define-from-file=$DefineFile 2>&1 | Tee-Object -FilePath $log
$flutterExit = $LASTEXITCODE
$ErrorActionPreference = $prevEap
if ($flutterExit -ne 0) { throw "apk build failed $flutterExit" }

$apkSrc = Join-Path $Repo 'build\app\outputs\flutter-apk\app-release.apk'
$apkDst = Join-Path $Provas 'fleaber-3102-release.apk'
Copy-Item $apkSrc $apkDst -Force

& powershell -NoProfile -File (Join-Path $Repo 'tool\reports\mission-310\delivery_gate_prod.ps1') `
  -ArtifactPath $apkDst -ArtifactKind apk -EvidenceDir $Evidence -SkipFlutterTest
if ($LASTEXITCODE -ne 0) { throw "APK_ARTIFACT_GATE_FAIL exit=$LASTEXITCODE — refuse install/publish" }

$sha = (Get-FileHash $apkDst -Algorithm SHA256).Hash
Set-Content (Join-Path $Provas 'fleaber-3102-release.apk.sha256') "$sha  fleaber-3102-release.apk" -Encoding ascii

Remove-Item $DefineFile -Force -ErrorAction SilentlyContinue
Write-Host "APK_3102_PROD_OK sha=$sha path=$apkDst"

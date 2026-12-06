#Requires -Version 5.1
# Mission 312 E81 FINAL bake — APK 3121 / stamp 312-C1-E02 PROD-only (NO-GO comercial / Stripe TEST inside PROD).
$ErrorActionPreference = 'Stop'
$Repo = if ($env:FLEABER_BAKE_REPO) { $env:FLEABER_BAKE_REPO } else { 'C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a3-312' }
$MainRepo = 'C:\Users\Casa\Desktop\Fleaber\fleaber'
Set-Location $Repo
$sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
$env:ANDROID_HOME = $sdk
$env:ANDROID_SDK_ROOT = $sdk
$env:PATH = "C:\desenvolvimento\flutter\bin;$env:LOCALAPPDATA\flutter\bin;C:\flutter\bin;$sdk\platform-tools;$env:PATH"
$Report = Join-Path $MainRepo 'tool\reports\mission-312'
$Evidence = Join-Path $MainRepo '00-fleahub-zips\312-work\a3-e81-bake-evidence'
$DefineFile = Join-Path $Report '_tmp\fleaber_prod_defines.json'
$envPath = Join-Path $MainRepo 'tool\live_ops_production.env'
$BuildNumber = '3121'
$Stamp = '312-C1-E02'
$adb = Join-Path $sdk 'platform-tools\adb.exe'
New-Item -ItemType Directory -Force -Path (Join-Path $Report 'provas'), (Join-Path $Report '_tmp'), $Evidence | Out-Null

$gitSha = (git -C $Repo rev-parse HEAD).Trim()
$gitShort = $gitSha.Substring(0, 7)
Write-Host "BAKE_REPO=$Repo SHA=$gitSha STAMP=$Stamp BUILD=$BuildNumber"

python -c @"
import json, pathlib
anon = pathlib.Path(r'$envPath').read_text(encoding='utf-8')
val=None
for line in anon.splitlines():
    if line.strip().startswith('SUPABASE_ANON_KEY'):
        val=line.split('=',1)[1].strip().strip('\"').strip(\"'\")
        break
assert val and len(val)>=100
obj={
  'FLEABER_ENV':'production',
  'FLEABER_SUPABASE_URL':'https://bpmpkzwnrbmuqnhgdscf.supabase.co',
  'FLEABER_SUPABASE_ANON_KEY':val,
  'FLEABER_PUBLIC_REGISTRATION':'true',
  'FLEABER_LIVE_BAG_SHIPPING_QUOTE':'true',
}
path=pathlib.Path(r'$DefineFile')
path.parent.mkdir(parents=True, exist_ok=True)
path.write_text(json.dumps(obj, ensure_ascii=False), encoding='utf-8')
print('defines_ok', len(val))
"@
if ($LASTEXITCODE -ne 0) { throw 'define file failed' }

# Refuse TEST ref in define file
$rawDef = Get-Content $DefineFile -Raw
if ($rawDef -match 'fxdknzrqjenzqcvnwqqq') { throw 'TEST supabase ref leaked into defines' }
if ($rawDef -notmatch 'bpmpkzwnrbmuqnhgdscf') { throw 'PROD ref missing from defines' }

Write-Host "=== flutter build apk $BuildNumber PROD ==="
& flutter build apk --release --build-number=$BuildNumber --build-name=1.0.0 `
  --dart-define-from-file=$DefineFile
if ($LASTEXITCODE -ne 0) { throw "apk build failed $LASTEXITCODE" }

$apkSrc = Join-Path $Repo 'build\app\outputs\flutter-apk\app-release.apk'
$apkDst = Join-Path $Report "provas\fleaber-$BuildNumber-release.apk"
$apkEvidence = Join-Path $Evidence "fleaber-$BuildNumber-release.apk"
Copy-Item $apkSrc $apkDst -Force
Copy-Item $apkSrc $apkEvidence -Force
$hash = Get-FileHash $apkSrc -Algorithm SHA256
$hash | Format-List | Tee-Object (Join-Path $Evidence "apk_${BuildNumber}_sha256.txt")
@"
mission=312
stamp=$Stamp
build_number=$BuildNumber
build_name=1.0.0
git_sha=$gitSha
git_short=$gitShort
supabase=bpmpkzwnrbmuqnhgdscf
fleaber_env=production
apk=$apkDst
sha256=$($hash.Hash)
baked_at_utc=$((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'))
no_go_comercial=true
stripe=TEST
dpd=OFF
e81_final=true
"@ | Set-Content (Join-Path $Evidence 'apk_312_e81_bake_meta.txt') -Encoding utf8
Write-Host "APK_OK $apkDst sha=$($hash.Hash)"

$serials = @('a698f0de', 'JRK7AINR9DIJEQ8P') # TCL, Redmi
$devices = & $adb devices | Select-String -Pattern 'device$' | ForEach-Object { ($_ -split '\s+')[0] }
$installLog = Join-Path $Evidence 'apk_312_e81_install_both.txt'
'' | Set-Content $installLog -Encoding utf8
foreach ($serial in $serials) {
  if ($devices -notcontains $serial) {
    "MISSING $serial" | Add-Content $installLog
    Write-Host "MISSING_DEVICE $serial"
    continue
  }
  Write-Host "=== install $serial ==="
  & $adb -s $serial install -r $apkSrc
  if ($LASTEXITCODE -ne 0) { throw "install failed $serial $LASTEXITCODE" }
  & $adb -s $serial shell am force-stop pt.fleaber.app
  & $adb -s $serial shell am start -n pt.fleaber.app/.MainActivity
  Start-Sleep -Seconds 3
  $pidApp = (& $adb -s $serial shell pidof pt.fleaber.app).Trim()
  $verDump = & $adb -s $serial shell dumpsys package pt.fleaber.app | Select-String -Pattern 'versionName|versionCode|lastUpdateTime' | Select-Object -First 8
  $verDump | Tee-Object (Join-Path $Evidence "pkg_$serial.txt")
  "OK serial=$serial pid=$pidApp" | Add-Content $installLog
  $verDump | ForEach-Object { $_.Line } | Add-Content $installLog
  Write-Host "INSTALL_OK $serial pid=$pidApp"
}
Write-Host 'APK_INSTALL_BOTH_DONE'

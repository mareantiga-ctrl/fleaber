#Requires -Version 5.1
# Mission 307.1 — unified APK 3071 + TCL install (NO-GO / Stripe TEST).
$ErrorActionPreference = 'Stop'
$Repo = 'C:\Users\Casa\Desktop\Fleaber\fleaber'
Set-Location $Repo
$sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
$env:ANDROID_HOME = $sdk
$env:ANDROID_SDK_ROOT = $sdk
$env:PATH = "C:\desenvolvimento\flutter\bin;$env:LOCALAPPDATA\flutter\bin;C:\flutter\bin;$sdk\platform-tools;$env:PATH"
$Report = Join-Path $Repo 'tool\reports\mission-3071'
$Evidence = Join-Path $Repo '00-fleahub-zips\307.1-work\a3-evidence'
$DefineFile = Join-Path $Report '_tmp\fleaber_prod_defines.json'
$envPath = Join-Path $Repo 'tool\live_ops_production.env'
$serialPrefer = 'JRK7AINR9DIJEQ8P'
New-Item -ItemType Directory -Force -Path (Join-Path $Report 'provas'), (Join-Path $Report '_tmp'), $Evidence | Out-Null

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

Write-Host '=== flutter build apk 3071 PROD ==='
& flutter build apk --release --build-number=3071 --build-name=1.0.0 `
  --dart-define-from-file=$DefineFile
if ($LASTEXITCODE -ne 0) { throw "apk build failed $LASTEXITCODE" }

$apkSrc = Join-Path $Repo 'build\app\outputs\flutter-apk\app-release.apk'
$apkDst = Join-Path $Report 'provas\fleaber-3071-release.apk'
$apkEvidence = Join-Path $Evidence 'fleaber-3071-release.apk'
Copy-Item $apkSrc $apkDst -Force
Copy-Item $apkSrc $apkEvidence -Force
Write-Host "APK $apkDst"
Get-Item $apkDst | Format-List Name, Length, LastWriteTime
Get-FileHash $apkDst -Algorithm SHA256 | Format-List | Tee-Object (Join-Path $Evidence 'apk_3071_sha256.txt')

$adb = Join-Path $sdk 'platform-tools\adb.exe'
$devices = & $adb devices | Select-String -Pattern 'device$' | ForEach-Object { ($_ -split '\s+')[0] }
$serial = $null
if ($devices -contains $serialPrefer) { $serial = $serialPrefer }
elseif ($devices) { $serial = $devices | Select-Object -First 1 }

if ($serial) {
  Write-Host "=== install $serial ==="
  & $adb -s $serial install -r $apkSrc
  if ($LASTEXITCODE -ne 0) { throw "install failed $LASTEXITCODE" }
  & $adb -s $serial shell am force-stop pt.fleaber.app
  & $adb -s $serial shell am start -n pt.fleaber.app/.MainActivity
  Start-Sleep -Seconds 4
  $pidApp = & $adb -s $serial shell pidof pt.fleaber.app
  Write-Host "pid=$pidApp"
  $verDump = & $adb -s $serial shell dumpsys package pt.fleaber.app | Select-String -Pattern 'versionName|versionCode' | Select-Object -First 6
  $verDump | Tee-Object (Join-Path $Evidence 'tcl_apk_3071.txt')
  Write-Host "APK_INSTALL_DONE serial=$serial"
} else {
  Write-Host 'NO_DEVICE — APK built only'
  'NO_DEVICE' | Set-Content (Join-Path $Evidence 'tcl_apk_3071.txt') -Encoding utf8
}

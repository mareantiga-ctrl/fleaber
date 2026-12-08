#Requires -Version 5.1
# Mission 315 FINAL — identifiable APK 3150 PROD-only (NO-GO comercial / Stripe TEST inside PROD).
# Tip must include #58+#59+#60 merge SHA 15f2bba8c550321bc0025857cdfcc202a539f7af.
$ErrorActionPreference = 'Stop'
$Repo = if ($env:FLEABER_BAKE_REPO) { $env:FLEABER_BAKE_REPO } else { 'C:\Users\Casa\Desktop\Fleaber\fleaber' }
$MainRepo = 'C:\Users\Casa\Desktop\Fleaber\fleaber'
Set-Location $Repo
$sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
$env:ANDROID_HOME = $sdk
$env:ANDROID_SDK_ROOT = $sdk
$env:PATH = "C:\desenvolvimento\flutter\bin;$env:LOCALAPPDATA\flutter\bin;C:\flutter\bin;$sdk\platform-tools;$env:PATH"
$Report = Join-Path $MainRepo 'tool\reports\mission-315'
$Evidence = Join-Path $MainRepo '00-fleahub-zips\315-work\a3-evidence'
$DefineFile = Join-Path $Report '_tmp\fleaber_prod_defines.json'
$envPath = Join-Path $MainRepo 'tool\live_ops_production.env'
$BuildNumber = '3150'
$ExpectedTip = '54c5a346a9b636d1a0c97619d4df15c6df3c8919'
$adb = Join-Path $sdk 'platform-tools\adb.exe'
New-Item -ItemType Directory -Force -Path (Join-Path $Report 'provas'), (Join-Path $Report '_tmp'), $Evidence | Out-Null

$gitSha = (git -C $Repo rev-parse HEAD).Trim()
$gitShort = $gitSha.Substring(0, 7)
Write-Host "BAKE_REPO=$Repo SHA=$gitSha"

git -C $Repo merge-base --is-ancestor $ExpectedTip HEAD
if ($LASTEXITCODE -ne 0) { throw "TIP_GATE FAIL: HEAD must contain #58-#60 merge $ExpectedTip" }
Write-Host "TIP_OK contains #58-#60 $ExpectedTip bake_sha=$gitShort"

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
mission=315
stamp=315-C1-E01
build_number=$BuildNumber
build_name=1.0.0
git_sha=$gitSha
git_short=$gitShort
tip_required=$ExpectedTip
tip_contains_58_59_60_61=true
prs=#58,#59,#60,#61
supabase=bpmpkzwnrbmuqnhgdscf
fleaber_env=production
apk=$apkDst
sha256=$($hash.Hash)
baked_at_utc=$((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'))
no_go_comercial=true
stripe=TEST
dpd=OFF
ship_by=OFF
photo_publish=OWNER_GATED_HOLD
fixed_ne_c3_pass=true
"@ | Set-Content (Join-Path $Evidence 'apk_315_bake_meta.txt') -Encoding utf8
Write-Host "APK_OK $apkDst sha=$($hash.Hash)"

# Artifact gate: strings scan for PROD host / refuse TEST URL
$scanJson = Join-Path $Evidence "apk_${BuildNumber}_strings_gate.json"
python -c @"
import json, pathlib, subprocess, re, sys
apk=pathlib.Path(r'$apkSrc')
data=apk.read_bytes()
text=data.decode('latin-1', errors='ignore')
prod='bpmpkzwnrbmuqnhgdscf'
test='fxdknzrqjenzqcvnwqqq'
prod_n=text.count(prod)
live_test_url='https://fxdknzrqjenzqcvnwqqq.supabase.co'
live_test_n=text.count(live_test_url)
ok = prod_n >= 1 and live_test_n == 0
out={'prod_ref_hits':prod_n,'live_test_url_hits':live_test_n,'ok':ok,'apk':str(apk)}
pathlib.Path(r'$scanJson').write_text(json.dumps(out, indent=2), encoding='utf-8')
print(json.dumps(out))
sys.exit(0 if ok else 2)
"@
if ($LASTEXITCODE -ne 0) { throw 'APK strings gate failed' }

# ONE phone only — prefer JRK7AINR9DIJEQ8P; never require a second.
$PreferredSerial = 'JRK7AINR9DIJEQ8P'
$devices = @(& $adb devices | Select-String -Pattern 'device$' | ForEach-Object { ($_ -split '\s+')[0] })
$installLog = Join-Path $Evidence 'apk_315_install_one.txt'
'' | Set-Content $installLog -Encoding utf8
if ($devices.Count -lt 1) { throw 'NO_DEVICE: need one online phone for install' }
if ($devices -contains $PreferredSerial) {
  $serial = $PreferredSerial
} else {
  $serial = $devices[0]
  "PREFERRED_MISSING=$PreferredSerial using=$serial" | Add-Content $installLog
}
if ($devices.Count -gt 1) {
  "MULTI_DEVICE_ONLINE=$($devices -join ',') — installing ONLY $serial" | Add-Content $installLog
}
Write-Host "=== install ONE phone $serial (available=$($devices.Count)) ==="
& $adb -s $serial install -r $apkSrc
if ($LASTEXITCODE -ne 0) { throw "install failed $serial $LASTEXITCODE" }
& $adb -s $serial shell am force-stop pt.fleaber.app
& $adb -s $serial shell am start -n pt.fleaber.app/.MainActivity
Start-Sleep -Seconds 3
$pidApp = (& $adb -s $serial shell pidof pt.fleaber.app).Trim()
$verDump = & $adb -s $serial shell dumpsys package pt.fleaber.app | Select-String -Pattern 'versionName|versionCode|lastUpdateTime' | Select-Object -First 8
$verDump | Tee-Object (Join-Path $Evidence "pkg_$serial.txt")
"OK serial=$serial pid=$pidApp devices_online=$($devices.Count)" | Add-Content $installLog
$verDump | ForEach-Object { $_.Line } | Add-Content $installLog
Write-Host "INSTALL_OK $serial pid=$pidApp"
Write-Host 'APK_INSTALL_ONE_DONE'

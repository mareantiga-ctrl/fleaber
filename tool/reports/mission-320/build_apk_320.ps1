#Requires -Version 5.1
# Mission 320 — APK 3200 bake + install JRK7 + a698 (PROD dart-defines).
$ErrorActionPreference = 'Stop'
$Repo = if ($env:FLEABER_BAKE_REPO) { $env:FLEABER_BAKE_REPO } else { 'C:\Users\Casa\Desktop\Fleaber\fleaber' }
$MainRepo = 'C:\Users\Casa\Desktop\Fleaber\fleaber'
$Report = Join-Path $MainRepo 'tool\reports\mission-320'
$Evidence = Join-Path $MainRepo '00-fleahub-zips\320-work\a3-evidence'
$Provas = Join-Path $Report 'provas'
$prodUrl = 'https://bpmpkzwnrbmuqnhgdscf.supabase.co'
$envPath = Join-Path $MainRepo 'tool\live_ops_production.env'
$BuildNumber = '3200'
$Devices = @('JRK7AINR9DIJEQ8P', 'a698f0de')

Set-Location $Repo
$env:PATH = "C:\desenvolvimento\flutter\bin;$env:LOCALAPPDATA\flutter\bin;C:\flutter\bin;$env:PATH"
$gitSha = (git -C $Repo rev-parse HEAD).Trim()
New-Item -ItemType Directory -Force -Path $Provas, $Evidence | Out-Null

$anon = $null
Get-Content $envPath -Encoding UTF8 | ForEach-Object {
  if ($_ -match '^\s*SUPABASE_ANON_KEY\s*=\s*(.*)$') {
    $anon = $Matches[1].Trim().Trim('"').Trim("'")
  }
}
if (-not $anon) { throw 'anon missing' }
if ($anon -match 'fxdknzrqjenzqcvnwqqq') { throw 'TEST anon leaked' }

# Align versionCode with Hub build_number
$manifest = Join-Path $Repo 'android\local.properties'
# Prefer flutter --build-number
Write-Host "=== flutter build apk ($BuildNumber) sha=$gitSha ==="
& flutter build apk --release `
  --build-number=$BuildNumber `
  --dart-define=FLEABER_ENV=production `
  --dart-define=FLEABER_SUPABASE_URL=$prodUrl `
  --dart-define=FLEABER_SUPABASE_ANON_KEY=$anon `
  --dart-define=FLEABER_LIVE_BAG_SHIPPING_QUOTE=true
if ($LASTEXITCODE -ne 0) { throw "apk build failed $LASTEXITCODE" }

$apkSrc = Join-Path $Repo 'build\app\outputs\flutter-apk\app-release.apk'
$apkOut = Join-Path $Provas "fleaber-$BuildNumber-release.apk"
Copy-Item -Force $apkSrc $apkOut
$sha = (Get-FileHash -Algorithm SHA256 $apkOut).Hash
Set-Content -Encoding ASCII (Join-Path $Provas "fleaber-$BuildNumber-release.apk.sha256") $sha
Copy-Item -Force $apkOut (Join-Path $Evidence "fleaber-$BuildNumber-release.apk")
Set-Content -Encoding ASCII (Join-Path $Evidence "apk_${BuildNumber}_sha256.txt") $sha
Write-Host "APK OK $apkOut SHA256=$sha"

$installLog = Join-Path $Evidence 'apk_320_install_both.txt'
'' | Set-Content $installLog
foreach ($d in $Devices) {
  Write-Host "=== adb install $d ==="
  adb -s $d install -r -d $apkOut | Tee-Object -FilePath $installLog -Append
  adb -s $d shell dumpsys package pt.fleaber.app | Select-String 'versionCode' | Tee-Object -FilePath $installLog -Append
  adb -s $d shell am force-stop pt.fleaber.app
  adb -s $d shell input keyevent KEYCODE_HOME
}
Write-Host 'Devices freed (force-stop + HOME).'

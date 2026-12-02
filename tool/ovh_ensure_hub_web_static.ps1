#Requires -Version 5.1
# Ensures PWA + Flutter static assets exist in a Hub deploy folder (post flutter build web).
param(
  [Parameter(Mandatory = $true)][string]$HubDeploy,
  [Parameter(Mandatory = $true)][string]$RepoDeployRoot
)

$ErrorActionPreference = 'Stop'

$required = @(
  'index.html',
  'main.dart.js',
  'manifest.json',
  'icons\Icon-192.png',
  'icons\Icon-512.png',
  'canvaskit\canvaskit.js'
)
$missing = @()
foreach ($rel in $required) {
  if (-not (Test-Path (Join-Path $HubDeploy $rel))) { $missing += $rel }
}

$manifest = Join-Path $HubDeploy 'manifest.json'
if (-not (Test-Path $manifest)) {
  $srcManifest = Join-Path $RepoDeployRoot 'fleahub\manifest.json'
  if (-not (Test-Path $srcManifest)) {
    $repoRoot = Split-Path (Split-Path $RepoDeployRoot -Parent) -Parent
    $srcManifest = Join-Path $repoRoot 'web\manifest.json'
  }
  if (Test-Path $srcManifest) {
    Copy-Item $srcManifest $manifest -Force
    Write-Host "COPIED manifest from $srcManifest"
  }
}

$manifestBody = Get-Content $manifest -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
if ($manifestBody -and $manifestBody.TrimStart().StartsWith('<')) {
  throw "manifest.json is HTML, not JSON — aborting publish stage"
}
if (-not $manifestBody -or $manifestBody.Trim().Length -lt 8) {
  throw 'manifest.json missing or empty after ensure'
}

foreach ($rel in $required) {
  if (-not (Test-Path (Join-Path $HubDeploy $rel))) { $missing += $rel }
}
if ($missing.Count -gt 0) {
  throw ("Hub static gate FAIL — missing: " + ($missing -join ', '))
}
Write-Host "HUB_STATIC_OK $HubDeploy"
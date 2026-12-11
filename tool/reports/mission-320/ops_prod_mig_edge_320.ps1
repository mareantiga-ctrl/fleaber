#Requires -Version 5.1
# Mission 320 — apply PROD migrations + deploy Edge (CredMan / live_ops).
# NEVER touch TEST fxdknzrqjenzqcvnwqqq.
$ErrorActionPreference = 'Stop'
$prodRef = 'bpmpkzwnrbmuqnhgdscf'
$Repo = if ($env:FLEABER_BAKE_REPO) { $env:FLEABER_BAKE_REPO } else { 'C:\Users\Casa\Desktop\Fleaber\fleaber' }
Set-Location $Repo

Write-Host "=== supabase link/db push PROD $prodRef ==="
# Expect: supabase login + access token with PROD project already configured.
& supabase db push --project-ref $prodRef
if ($LASTEXITCODE -ne 0) { throw "db push failed $LASTEXITCODE" }

Write-Host "=== deploy edges via safe wrapper ==="
& powershell -File (Join-Path $Repo 'tool\deploy_edge_functions_safe.ps1') `
  -ProjectRef $prodRef `
  -Functions 'create-payment-intent,create-live-tip-checkout'
if ($LASTEXITCODE -ne 0) { throw "edge deploy failed $LASTEXITCODE" }

Write-Host 'OPS OK — verify anon signup RPCs denied + App Stripe return 303→apex'

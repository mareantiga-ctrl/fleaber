#Requires -Version 5.1
<#
.SYNOPSIS
  Recusa deploy para Supabase TEST e funções destrutivas (Mission 310.2).

.EXAMPLE
  powershell -File tool/deploy_edge_functions_safe.ps1 -ProjectRef bpmpkzwnrbmuqnhgdscf -Functions create-payment-intent,stripe-webhook
#>
param(
  [Parameter(Mandatory = $true)][string]$ProjectRef,
  [Parameter(Mandatory = $true)][string]$Functions
)

$ErrorActionPreference = 'Stop'
$prodRef = 'bpmpkzwnrbmuqnhgdscf'
$forbiddenTestRef = 'fxdknzrqjenzqcvnwqqq'

# Mission 310.2: PROD only — AllowDestructiveStaging removed entirely.
if ([string]::IsNullOrWhiteSpace($ProjectRef)) {
  throw 'RECUSADO 310.2: -ProjectRef obrigatorio — sem fallback silencioso para Supabase TEST.'
}
if ($ProjectRef -eq $forbiddenTestRef) {
  throw "RECUSADO 310.2: deploy para Supabase TEST ($forbiddenTestRef) bloqueado permanentemente. SUPABASE PROD ONLY=$prodRef. (AllowDestructiveStaging removido.)"
}
if ($ProjectRef -ne $prodRef) {
  throw "RECUSADO 310.2: ProjectRef '$ProjectRef' nao e producao ($prodRef)."
}

$denyEverywhere = @(
  'zip1442-secret-probe',
  '_zip143_secret_probe',
  'delete-test-account',
  'sec-fase2-e2e-oversell'
)

$names = @($Functions.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if ($names.Count -eq 0) { throw 'Lista -Functions vazia.' }

foreach ($fn in $names) {
  if ($denyEverywhere -contains $fn) {
    throw "RECUSADO 310.2: '$fn' permanently denied — never deploy (PROD-only lane)."
  }
}

# C1-308.2: funções cujo deploy a partir de stub local apagaria correcções PROD.
# Exige passagem do drift guard (repo == PROD) antes de publicar.
$requireDriftGuard = @(
  'stripe-webhook',
  'refund-order',
  'create-connect-account'
)
$needGuard = $false
foreach ($fn in $names) {
  if ($requireDriftGuard -contains $fn) { $needGuard = $true }
}
if ($needGuard) {
  $guard = Join-Path $PSScriptRoot 'reports\mission-308.2\A1\tests\webhook_drift_guard.ps1'
  if (-not (Test-Path $guard)) {
    throw "RECUSADO 308.2: falta drift guard em $guard — nao deployar stripe-webhook/refund-order/create-connect-account sem prova repo==PROD."
  }
  Write-Host "Pre-flight drift guard (308.2)..." -ForegroundColor Yellow
  & powershell -NoProfile -File $guard
  if ($LASTEXITCODE -ne 0) {
    throw "RECUSADO 308.2: drift repo vs PROD — sincronizar Git a partir de PROD antes de deploy (ver mission-308.2 A1)."
  }
}

Write-Host "Deploy seguro: project=$ProjectRef functions=$($names -join ',')" -ForegroundColor Cyan
foreach ($fn in $names) {
  & npx --yes supabase functions deploy $fn --project-ref $ProjectRef --yes
  if ($LASTEXITCODE -ne 0) { throw "Deploy falhou: $fn" }
}
Write-Host 'OK' -ForegroundColor Green

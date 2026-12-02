#Requires -Version 5.1
<#
.SYNOPSIS
  Recusa deploy de Edge Functions destrutivas / TEST-project por omissão (Mission 310.1).

.EXAMPLE
  powershell -File tool/deploy_edge_functions_safe.ps1 -ProjectRef bpmpkzwnrbmuqnhgdscf -Functions create-payment-intent,stripe-webhook
  # Archaeology only (requires explicit allow):
  powershell -File tool/deploy_edge_functions_safe.ps1 -ProjectRef fxdknzrqjenzqcvnwqqq -Functions delete-test-account -AllowDestructiveStaging
#>
param(
  [Parameter(Mandatory = $true)][string]$ProjectRef,
  [Parameter(Mandatory = $true)][string]$Functions,
  [switch]$AllowDestructiveStaging
)

$ErrorActionPreference = 'Stop'
$prodRef = 'bpmpkzwnrbmuqnhgdscf'
$stagingRef = 'fxdknzrqjenzqcvnwqqq'

# Mission 310 / 310.1: never silently default to the test project.
if ([string]::IsNullOrWhiteSpace($ProjectRef)) {
  throw 'RECUSADO 310.1: -ProjectRef obrigatorio — sem fallback silencioso para Supabase TEST.'
}
if ($ProjectRef -ne $prodRef -and $ProjectRef -ne $stagingRef) {
  throw "RECUSADO 310.1: ProjectRef '$ProjectRef' nao e producao ($prodRef) nem testes isolados ($stagingRef)."
}
# Fail-closed: TEST project deploys require explicit archaeology flag.
if ($ProjectRef -eq $stagingRef -and -not $AllowDestructiveStaging) {
  throw "RECUSADO 310.1: deploy para Supabase TEST ($stagingRef) bloqueado. Use -AllowDestructiveStaging so para arqueologia (nunca delivery). SUPABASE PROD ONLY=$prodRef."
}

$denyEverywhere = @(
  'zip1442-secret-probe',
  '_zip143_secret_probe'
)

$denyOnProd = @(
  'delete-test-account',
  'sec-fase2-e2e-oversell'
)

$names = @($Functions.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if ($names.Count -eq 0) { throw 'Lista -Functions vazia.' }

$isProd = $ProjectRef -eq $prodRef
$isStaging = $ProjectRef -eq $stagingRef

foreach ($fn in $names) {
  if ($denyEverywhere -contains $fn) {
    throw "RECUSADO (Mission 253): '$fn' permanently retired — never redeploy."
  }
  if ($denyOnProd -contains $fn) {
    if ($isProd) {
      throw "RECUSADO: nao fazer deploy de '$fn' para PRODUCAO ($prodRef)."
    }
    if (-not $isStaging) {
      throw "RECUSADO: '$fn' so pode ir para staging ($stagingRef), nao para '$ProjectRef'."
    }
    if (-not $AllowDestructiveStaging) {
      throw "RECUSADO: deploy de '$fn' exige -AllowDestructiveStaging (staging apenas)."
    }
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


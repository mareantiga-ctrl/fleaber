# Isolated predicate tests — no PROD. Exit 0 = assertions hold on expected logic.
$ErrorActionPreference = 'Stop'
$fail = 0
function Assert($cond, $msg) {
  if (-not $cond) { Write-Host "FAIL $msg"; $script:fail++ } else { Write-Host "PASS $msg" }
}

# Simulate v_has_stripe post-901
function Has-Stripe($session, $pi, $status) {
  return [bool](($session) -or ($pi))  # status alone MUST NOT count
}
Assert (-not (Has-Stripe $null $null 'payment_processing')) 'bare payment_processing is not stripe'
Assert (Has-Stripe 'cs_x' $null 'payment_processing') 'session counts'
Assert (Has-Stripe $null 'pi_x' 'drafted') 'pi counts'

# Queue GC rule desired
function Should-GcQueue($attemptStatus, $hasStripeIds) {
  return ($attemptStatus -eq 'timed_out' -and -not $hasStripeIds)
}
Assert (Should-GcQueue 'timed_out' $false) 'timed_out without stripe should GC'
Assert (-not (Should-GcQueue 'payment_processing' $true)) 'live stripe should not GC'

# cancelado+paid invariant
function Is-MoneyTerminalOdd($status, $paid, $refund) {
  return ($status -eq 'cancelado' -and $paid -gt 0)
}
Assert (Is-MoneyTerminalOdd 'cancelado' 1061 're_x') 'cancelado+paid flagged'

if ($fail -gt 0) { Write-Host "RESULT FAIL count=$fail"; exit 1 }
Write-Host 'RESULT PASS'
exit 0

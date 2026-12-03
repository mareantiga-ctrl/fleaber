/// Missão 311 / AD-311-04 — rifas descontinuadas (owner 2026-12-03).
///
/// Sem novos fluxos de criar rifa. Histórico / estado existente pode
/// continuar legível (UI read-only + RPCs A2). Gorjetas / reservas intactas.
const bool kLiveRafflesDiscontinued = true;

bool get liveRaffleCreateAllowed => !kLiveRafflesDiscontinued;

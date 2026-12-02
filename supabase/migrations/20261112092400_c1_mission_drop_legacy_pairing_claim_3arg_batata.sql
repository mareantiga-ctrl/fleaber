-- C1: drop legacy 3-arg batata_ps_claim_pairing (Edge uses 4-arg with p_client_ip).
-- Prevents accidental GRANT regression on unused overload.

drop function if exists public.batata_ps_claim_pairing(text, text, text);

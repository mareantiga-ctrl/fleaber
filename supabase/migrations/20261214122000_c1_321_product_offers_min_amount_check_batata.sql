-- Mission 321 C1 / LM-00918 · LM-00913 — defense-in-depth underpay CHECK.
-- Trigger batata_product_offers_guard_authority already enforces min €1 and
-- >= 40% of list (mission 300). Tighten table CHECK from amount > 0 to amount >= 1.
-- Expire pending underpay residues first; NOT VALID if historical rows remain.

BEGIN;

UPDATE public.product_offers
   SET status = 'expired',
       responded_at = coalesce(responded_at, timezone('utc', now()))
 WHERE amount < 1
   AND status = 'pending';

ALTER TABLE public.product_offers
  DROP CONSTRAINT IF EXISTS product_offers_amount_check;

ALTER TABLE public.product_offers
  ADD CONSTRAINT product_offers_amount_check
  CHECK (amount >= 1::numeric AND amount <= 100000::numeric) NOT VALID;

-- Validate when no legacy underpay rows remain (no-op fails safely via DO).
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.product_offers WHERE amount < 1) THEN
    ALTER TABLE public.product_offers
      VALIDATE CONSTRAINT product_offers_amount_check;
  END IF;
END $$;

COMMIT;

-- Mission 321 C1 — drafts must not be marketplace-listed (OWN-E86-ANUNCIOS-REFS higiene).
-- Hygiene already cleared residual rows; enforce going forward.

UPDATE products
SET list_on_marketplace = false
WHERE is_draft IS TRUE
  AND COALESCE(list_on_marketplace, false) IS TRUE;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'products_draft_not_listed_chk'
  ) THEN
    ALTER TABLE public.products
      ADD CONSTRAINT products_draft_not_listed_chk
      CHECK (
        NOT (COALESCE(is_draft, false) AND COALESCE(list_on_marketplace, false))
      );
  END IF;
END $$;

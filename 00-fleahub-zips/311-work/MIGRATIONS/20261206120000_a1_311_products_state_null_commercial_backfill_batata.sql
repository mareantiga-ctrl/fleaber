-- A1 Mission 311 fecho definitivo
-- C3: ~170 products with products.state IS NULL
--
-- products.state = physical condition vocab (Novo | Muito bom | Bom | Satisfatório | Com Defeito)
-- Commercial legitimacy uses is_draft / is_sold / list_on_marketplace / available_for_live.
-- NEVER blind one-state force: fill only when seller has a modal non-null condition.
--
-- Fill cohorts (coordinator GO 2026-12-06):
--   1) list_on_marketplace = true  (active listed + draft-listed hygiene)
--   2) is_sold = true              (sold historical display)
--   3) unpublished non-draft with seller modal state
-- Keep NULL (justified residual):
--   * pure drafts (is_draft AND NOT list_on_marketplace) — form allows
--   * live-only / unpublished with NO seller mode — no legitimate signal
--   * fill-cohort rows that fail batata_products_owner_guard price/title
--     invariants (cannot set state without mutating commercial price/title)

BEGIN;

-- Snapshot counts into a NOTICE for apply logs (proof also captured externally).
DO $$
DECLARE
  v_before int;
BEGIN
  SELECT count(*)::int INTO v_before FROM public.products WHERE state IS NULL;
  RAISE NOTICE 'A1-311 products.state NULL before=%', v_before;
END $$;

WITH seller_mode AS (
  SELECT
    seller_id,
    mode() WITHIN GROUP (ORDER BY state) AS mode_state
  FROM public.products
  WHERE state IS NOT NULL
  GROUP BY seller_id
),
targets AS (
  SELECT
    p.id,
    sm.mode_state
  FROM public.products p
  INNER JOIN seller_mode sm ON sm.seller_id = p.seller_id
  WHERE p.state IS NULL
    AND sm.mode_state IS NOT NULL
    AND (
      -- active / draft-listed marketplace rows
      coalesce(p.list_on_marketplace, false) = true
      -- sold historical
      OR coalesce(p.is_sold, false) = true
      -- unpublished inventory (not pure draft) with seller mode
      OR (
        coalesce(p.is_draft, false) = false
        AND coalesce(p.list_on_marketplace, false) = false
      )
    )
    -- Skip rows that would raise invalid_product_price/title on UPDATE
    -- (owner_guard validates the whole NEW row even for state-only patches).
    AND (
      (
        coalesce(p.is_draft, false) = true
        AND p.price IS NOT NULL
        AND p.price >= 0
        AND p.price <= 100000
      )
      OR (
        coalesce(p.is_draft, false) = false
        AND p.price IS NOT NULL
        AND p.price >= 0.01
        AND p.price <= 100000
        AND p.title IS NOT NULL
        AND length(trim(p.title)) >= 1
        AND length(p.title) <= 120
      )
    )
)
UPDATE public.products p
SET state = public.batata_canonicalize_product_state(t.mode_state)
FROM targets t
WHERE p.id = t.id
  AND p.state IS NULL;

DO $$
DECLARE
  v_after int;
  v_draft int;
  v_live_no_mode int;
  v_other_no_mode int;
BEGIN
  SELECT count(*)::int INTO v_after FROM public.products WHERE state IS NULL;

  SELECT count(*)::int INTO v_draft
  FROM public.products
  WHERE state IS NULL
    AND coalesce(is_draft, false) = true
    AND coalesce(list_on_marketplace, false) = false;

  SELECT count(*)::int INTO v_live_no_mode
  FROM public.products p
  WHERE p.state IS NULL
    AND coalesce(p.is_draft, false) = false
    AND coalesce(p.list_on_marketplace, false) = false
    AND coalesce(p.is_sold, false) = false
    AND coalesce(p.available_for_live, false) = true
    AND NOT EXISTS (
      SELECT 1 FROM public.products x
      WHERE x.seller_id = p.seller_id AND x.state IS NOT NULL
    );

  SELECT count(*)::int INTO v_other_no_mode
  FROM public.products p
  WHERE p.state IS NULL
    AND coalesce(p.is_draft, false) = false
    AND coalesce(p.list_on_marketplace, false) = false
    AND coalesce(p.is_sold, false) = false
    AND coalesce(p.available_for_live, false) = false
    AND NOT EXISTS (
      SELECT 1 FROM public.products x
      WHERE x.seller_id = p.seller_id AND x.state IS NOT NULL
    );

  RAISE NOTICE
    'A1-311 products.state NULL after=% draft_justified=% live_only_no_mode=% unpublished_no_mode=%',
    v_after, v_draft, v_live_no_mode, v_other_no_mode;

  -- Safety: marketplace-listed rows that pass owner_guard must not remain NULL.
  IF EXISTS (
    SELECT 1
    FROM public.products p
    WHERE p.state IS NULL
      AND coalesce(p.list_on_marketplace, false) = true
      AND (
        (
          coalesce(p.is_draft, false) = true
          AND p.price IS NOT NULL AND p.price >= 0 AND p.price <= 100000
        )
        OR (
          coalesce(p.is_draft, false) = false
          AND p.price IS NOT NULL AND p.price >= 0.01 AND p.price <= 100000
          AND p.title IS NOT NULL AND length(trim(p.title)) >= 1 AND length(p.title) <= 120
        )
      )
      AND EXISTS (
        SELECT 1 FROM public.products x
        WHERE x.seller_id = p.seller_id AND x.state IS NOT NULL
      )
  ) THEN
    RAISE EXCEPTION 'A1-311: residual NULL on guard-valid list_on_marketplace=true (unexpected)';
  END IF;
END $$;

COMMIT;

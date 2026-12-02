-- C7-F-006: notes client-supplied não marcam payment_in_progress
-- C7-F-007: vacation gate em checkout_begin (exceto attempts já em payment_processing)

-- Helper: strip forged stripe_checkout tags from buyer notes
create or replace function public.batata_sanitize_reservation_notes(p_notes text)
returns text
language sql
immutable
as $$
  select nullif(
    trim(
      regexp_replace(
        coalesce(p_notes, ''),
        'stripe_checkout:\S+',
        '',
        'gi'
      )
    ),
    ''
  );
$$;

-- Patch commerce begin vacation: wrap via replace of known function if exists
-- Inspect signature at apply time in apply script.

comment on function public.batata_sanitize_reservation_notes(text) is
  'C7-F-006: remove forged stripe_checkout tags from client notes';

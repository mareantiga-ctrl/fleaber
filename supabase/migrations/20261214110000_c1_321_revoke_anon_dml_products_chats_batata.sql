-- Mission 321 C1 — LM-01179 / LM-01223 defense-in-depth
-- Anon already cannot write products/chats via RLS (auth.uid() / seller checks).
-- FORCE RLS is on; REVOKE removes excess table DML grants that RT still flags.
-- Keep SELECT for marketplace browse (products) and any intentional public reads.

BEGIN;

REVOKE INSERT, UPDATE, DELETE ON TABLE public.products FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.chats FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.chat_messages FROM anon;

-- Explicit keep-select (idempotent if already granted)
GRANT SELECT ON TABLE public.products TO anon;

COMMIT;

-- ZIP216 / C9-F-004 — sem INSERT directo authenticated em public.orders.
-- Criação de encomendas só via SECURITY DEFINER (checkout_begin, raffle, service).

drop policy if exists "orders_insert_parties" on public.orders;

-- Defensa: se alguém recriar policy por engano, o trigger ainda coerge status;
-- o caminho REST autenticado deixa de ter WITH CHECK de insert de partes.

notify pgrst, 'reload schema';

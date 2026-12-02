-- C1-289.1: service_role needs DML on ops_finance_quarantine for TEST refund edge.
grant select, insert, update on table public.ops_finance_quarantine to service_role;

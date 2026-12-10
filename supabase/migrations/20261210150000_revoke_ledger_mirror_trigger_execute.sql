-- Trigger functions need no EXECUTE grant to fire; remove the default PUBLIC
-- grant so the ledger mirror is not exposed as an RPC endpoint (found by the
-- Supabase security advisor after the ledger migration was applied).
revoke all on function public.subscription_payments_mirror_to_ledger() from public, anon, authenticated;

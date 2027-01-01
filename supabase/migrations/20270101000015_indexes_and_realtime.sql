-- Orbit Speed & Realtime Migration (P1/P3):
-- 1. Ensure all core tables are in supabase_realtime publication.
-- 2. Add indexes on all filter/join/sort columns used by app queries & RLS.

-- ============================================================================
-- 1. Realtime publication (idempotent)
-- ============================================================================
do $$
declare
  t text;
  tables text[] := array[
    'funds',
    'memberships',
    'shares',
    'cycles',
    'payments',
    'draws',
    'payouts',
    'deposits',
    'audit_log',
    'notifications'
  ];
begin
  foreach t in array tables loop
    if not exists (
      select 1
      from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- ============================================================================
-- 2. Query & RLS indexes
-- ============================================================================
create index if not exists idx_funds_created_by on public.funds (created_by);
create index if not exists idx_funds_status on public.funds (status);
create index if not exists idx_funds_created_at on public.funds (created_at desc);

create index if not exists idx_memberships_fund_id on public.memberships (fund_id);
create index if not exists idx_memberships_user_id on public.memberships (user_id);
create index if not exists idx_memberships_fund_user_status on public.memberships (fund_id, user_id, status);
create index if not exists idx_memberships_status on public.memberships (status);

create index if not exists idx_shares_fund_id on public.shares (fund_id);
create index if not exists idx_shares_membership_id on public.shares (membership_id);

create index if not exists idx_cycles_fund_id on public.cycles (fund_id);
create index if not exists idx_cycles_fund_number on public.cycles (fund_id, number);
create index if not exists idx_cycles_status on public.cycles (status);

create index if not exists idx_payments_fund_id on public.payments (fund_id);
create index if not exists idx_payments_cycle_id on public.payments (cycle_id);
create index if not exists idx_payments_share_id on public.payments (share_id);
create index if not exists idx_payments_status on public.payments (status);

create index if not exists idx_draws_fund_id on public.draws (fund_id);
create index if not exists idx_draws_cycle_id on public.draws (cycle_id);

create index if not exists idx_payouts_fund_id on public.payouts (fund_id);
create index if not exists idx_payouts_cycle_id on public.payouts (cycle_id);

create index if not exists idx_deposits_fund_id on public.deposits (fund_id);
create index if not exists idx_deposits_membership_id on public.deposits (membership_id);
create index if not exists idx_deposits_status on public.deposits (status);

create index if not exists idx_audit_log_fund_created on public.audit_log (fund_id, created_at desc);
create index if not exists idx_notifications_user_created on public.notifications (user_id, created_at desc);

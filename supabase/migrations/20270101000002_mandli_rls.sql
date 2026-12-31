-- Mandli Phase 2: Row Level Security & Server-Enforced Permissions
-- Section 10 checklist:
-- 1. RLS enabled on every table: read only funds you belong to.
-- 2. Members cannot write payments, draws, or audit rows directly.
-- 3. audit_log allows insert only (via SECURITY DEFINER functions).

-- Automatically create a profile row when a new auth user signs up.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, display_name)
  values (
    new.id,
    coalesce(
      nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''),
      nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''),
      nullif(trim(new.raw_user_meta_data ->> 'name'), ''),
      ''
    )
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

-- Membership helper functions (SECURITY DEFINER avoids RLS recursion).
create or replace function public.is_fund_member(p_fund_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.memberships m
    where m.fund_id = p_fund_id
      and m.user_id = auth.uid()
      and m.status = 'approved'
  );
$$;

create or replace function public.is_fund_host(p_fund_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.memberships m
    where m.fund_id = p_fund_id
      and m.user_id = auth.uid()
      and m.status = 'approved'
      and m.role in ('host', 'co_host')
  );
$$;

-- Enable RLS on every table
alter table public.profiles enable row level security;
alter table public.funds enable row level security;
alter table public.memberships enable row level security;
alter table public.cycles enable row level security;
alter table public.shares enable row level security;
alter table public.deposits enable row level security;
alter table public.payments enable row level security;
alter table public.draws enable row level security;
alter table public.payouts enable row level security;
alter table public.audit_log enable row level security;
alter table public.push_subscriptions enable row level security;
alter table public.notifications enable row level security;

-- PROFILES
drop policy if exists "profiles_select_self_or_comember" on public.profiles;
create policy "profiles_select_self_or_comember"
on public.profiles for select to authenticated
using (
  id = auth.uid()
  or exists (
    select 1
    from public.memberships m1
    join public.memberships m2 on m1.fund_id = m2.fund_id
    where m1.user_id = auth.uid()
      and m1.status = 'approved'
      and m2.user_id = profiles.id
  )
);

drop policy if exists "profiles_insert_self" on public.profiles;
create policy "profiles_insert_self"
on public.profiles for insert to authenticated
with check (id = auth.uid());

drop policy if exists "profiles_update_self" on public.profiles;
create policy "profiles_update_self"
on public.profiles for update to authenticated
using (id = auth.uid())
with check (id = auth.uid());

-- FUNDS
drop policy if exists "funds_select_member" on public.funds;
create policy "funds_select_member"
on public.funds for select to authenticated
using (public.is_fund_member(id) or created_by = auth.uid());

drop policy if exists "funds_insert_creator" on public.funds;
create policy "funds_insert_creator"
on public.funds for insert to authenticated
with check (created_by = auth.uid());

drop policy if exists "funds_update_host_draft" on public.funds;
create policy "funds_update_host_draft"
on public.funds for update to authenticated
using (public.is_fund_host(id) and status = 'draft')
with check (public.is_fund_host(id));

-- MEMBERSHIPS
drop policy if exists "memberships_select_fund_member_or_self" on public.memberships;
create policy "memberships_select_fund_member_or_self"
on public.memberships for select to authenticated
using (public.is_fund_member(fund_id) or user_id = auth.uid());

drop policy if exists "memberships_update_host" on public.memberships;
create policy "memberships_update_host"
on public.memberships for update to authenticated
using (public.is_fund_host(fund_id))
with check (public.is_fund_host(fund_id));

-- CYCLES (read-only to members; created/advanced by DB functions)
drop policy if exists "cycles_select_member" on public.cycles;
create policy "cycles_select_member"
on public.cycles for select to authenticated
using (public.is_fund_member(fund_id));

-- SHARES (read-only to members; managed by DB functions)
drop policy if exists "shares_select_member" on public.shares;
create policy "shares_select_member"
on public.shares for select to authenticated
using (public.is_fund_member(fund_id));

-- DEPOSITS (read-only to members; managed by DB functions)
drop policy if exists "deposits_select_member" on public.deposits;
create policy "deposits_select_member"
on public.deposits for select to authenticated
using (public.is_fund_member(fund_id));

-- PAYMENTS (read-only to members; writes go through checked DB functions)
drop policy if exists "payments_select_member" on public.payments;
create policy "payments_select_member"
on public.payments for select to authenticated
using (public.is_fund_member(fund_id));

-- DRAWS (read-only to members; writes go through run_draw DB function)
drop policy if exists "draws_select_member" on public.draws;
create policy "draws_select_member"
on public.draws for select to authenticated
using (public.is_fund_member(fund_id));

-- PAYOUTS (read-only to members; writes go through checked DB functions)
drop policy if exists "payouts_select_member" on public.payouts;
create policy "payouts_select_member"
on public.payouts for select to authenticated
using (public.is_fund_member(fund_id));

-- AUDIT_LOG (read-only to members; insert-only via SECURITY DEFINER functions)
drop policy if exists "audit_log_select_member" on public.audit_log;
create policy "audit_log_select_member"
on public.audit_log for select to authenticated
using (public.is_fund_member(fund_id));

-- PUSH SUBSCRIPTIONS (owner only)
drop policy if exists "push_subscriptions_owner_all" on public.push_subscriptions;
create policy "push_subscriptions_owner_all"
on public.push_subscriptions for all to authenticated
using (user_id = auth.uid())
with check (user_id = auth.uid());

-- NOTIFICATIONS (recipient only)
drop policy if exists "notifications_select_owner" on public.notifications;
create policy "notifications_select_owner"
on public.notifications for select to authenticated
using (user_id = auth.uid());

drop policy if exists "notifications_update_owner" on public.notifications;
create policy "notifications_update_owner"
on public.notifications for update to authenticated
using (user_id = auth.uid())
with check (user_id = auth.uid());

-- Mandli Phase 2: Section 08 Schema & Constraints
-- Money is stored as whole paise. Ledger rows are never deleted.
-- Foreign keys stay inside the same fund via composite (fund_id, id) keys.

create extension if not exists pgcrypto;

-- 1. Profiles
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 2. Funds
create table if not exists public.funds (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) > 0),
  status text not null default 'draft'
    check (status in ('draft', 'active', 'completed')),
  instalment_paise integer not null check (instalment_paise > 0),
  total_shares integer not null check (total_shares >= 2),
  due_day integer not null check (due_day between 1 and 28),
  max_shares_per_member integer not null default 2
    check (max_shares_per_member >= 1),
  invite_hash text unique,
  invite_attempts integer not null default 0,
  created_by uuid not null references public.profiles(id),
  started_at timestamptz,
  created_at timestamptz not null default now()
);

-- Lock core rules once a fund has started
create or replace function public.enforce_fund_rules_lock()
returns trigger
language plpgsql
as $$
begin
  if old.status <> 'draft' then
    if new.instalment_paise <> old.instalment_paise
       or new.total_shares <> old.total_shares
       or new.due_day <> old.due_day then
      raise exception 'Fund rules (amount, share count, due day) are locked after start.';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_enforce_fund_rules_lock on public.funds;
create trigger trg_enforce_fund_rules_lock
before update on public.funds
for each row execute function public.enforce_fund_rules_lock();

-- 3. Memberships (host, co_host, member, guest)
create table if not exists public.memberships (
  id uuid primary key default gen_random_uuid(),
  fund_id uuid not null references public.funds(id) on delete cascade,
  user_id uuid references public.profiles(id) on delete set null,
  guest_name text,
  role text not null check (role in ('host', 'co_host', 'member', 'guest')),
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected')),
  accepted_rules_at timestamptz,
  created_at timestamptz not null default now(),
  constraint memberships_identity_check check (
    user_id is not null or (guest_name is not null and length(trim(guest_name)) > 0)
  ),
  constraint memberships_fund_id_unique unique (fund_id, id)
);

create unique index if not exists idx_memberships_fund_user_unique
  on public.memberships (fund_id, user_id)
  where user_id is not null;

-- 4. Cycles
create table if not exists public.cycles (
  id uuid primary key default gen_random_uuid(),
  fund_id uuid not null references public.funds(id) on delete cascade,
  number integer not null check (number >= 1),
  due_date date not null,
  status text not null default 'collecting'
    check (status in ('collecting', 'drawn', 'paid_out', 'closed')),
  created_at timestamptz not null default now(),
  constraint cycles_fund_number_unique unique (fund_id, number),
  constraint cycles_fund_id_unique unique (fund_id, id)
);

-- 5. Shares
create table if not exists public.shares (
  id uuid primary key default gen_random_uuid(),
  fund_id uuid not null references public.funds(id) on delete cascade,
  membership_id uuid not null,
  guarantor_id uuid,
  won_cycle_id uuid,
  created_at timestamptz not null default now(),
  constraint shares_fund_id_unique unique (fund_id, id),
  constraint shares_membership_same_fund_fk
    foreign key (fund_id, membership_id)
    references public.memberships(fund_id, id) on delete cascade,
  constraint shares_guarantor_same_fund_fk
    foreign key (fund_id, guarantor_id)
    references public.memberships(fund_id, id),
  constraint shares_won_cycle_same_fund_fk
    foreign key (fund_id, won_cycle_id)
    references public.cycles(fund_id, id),
  constraint shares_no_self_guarantor check (
    guarantor_id is null or guarantor_id <> membership_id
  )
);

-- 6. Deposits (separate ledger, never mixed with the pot)
create table if not exists public.deposits (
  id uuid primary key default gen_random_uuid(),
  fund_id uuid not null references public.funds(id) on delete cascade,
  share_id uuid not null unique,
  amount_paise integer not null check (amount_paise >= 0),
  state text not null default 'held'
    check (state in ('held', 'applied', 'returned')),
  updated_at timestamptz not null default now(),
  constraint deposits_share_same_fund_fk
    foreign key (fund_id, share_id)
    references public.shares(fund_id, id) on delete cascade
);

-- 7. Payments
create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  fund_id uuid not null references public.funds(id) on delete cascade,
  cycle_id uuid not null,
  share_id uuid not null,
  status text not null default 'due'
    check (status in (
      'due', 'claimed', 'confirmed', 'covered_deposit', 'covered_guarantor', 'reversed'
    )),
  source text not null default 'member'
    check (source in ('member', 'deposit', 'guarantor', 'self_confirmed', 'reversal')),
  reference text,
  proof_path text,
  rejection_reason text,
  confirmed_by uuid references public.profiles(id),
  confirmed_at timestamptz,
  created_at timestamptz not null default now(),
  constraint payments_cycle_share_unique unique (cycle_id, share_id),
  constraint payments_cycle_same_fund_fk
    foreign key (fund_id, cycle_id)
    references public.cycles(fund_id, id) on delete cascade,
  constraint payments_share_same_fund_fk
    foreign key (fund_id, share_id)
    references public.shares(fund_id, id) on delete cascade
);

-- 8. Draws (one winner a cycle, one win a share)
create table if not exists public.draws (
  id uuid primary key default gen_random_uuid(),
  fund_id uuid not null references public.funds(id) on delete cascade,
  cycle_id uuid not null unique,
  share_id uuid not null unique,
  eligible_ids uuid[] not null,
  drawn_by uuid references public.profiles(id),
  drawn_at timestamptz not null default now(),
  constraint draws_cycle_same_fund_fk
    foreign key (fund_id, cycle_id)
    references public.cycles(fund_id, id) on delete cascade,
  constraint draws_share_same_fund_fk
    foreign key (fund_id, share_id)
    references public.shares(fund_id, id) on delete cascade
);

-- 9. Payouts
create table if not exists public.payouts (
  id uuid primary key default gen_random_uuid(),
  fund_id uuid not null references public.funds(id) on delete cascade,
  cycle_id uuid not null unique,
  amount_paise integer not null check (amount_paise > 0),
  reference text,
  guarantor_accepted_at timestamptz,
  host_marked_by uuid references public.profiles(id),
  host_marked_at timestamptz,
  winner_acknowledged_at timestamptz,
  constraint payouts_cycle_same_fund_fk
    foreign key (fund_id, cycle_id)
    references public.cycles(fund_id, id) on delete cascade
);

-- 10. Audit log (append-only; never updated or deleted)
create table if not exists public.audit_log (
  id uuid primary key default gen_random_uuid(),
  fund_id uuid not null references public.funds(id) on delete cascade,
  actor uuid references public.profiles(id),
  action text not null,
  before_state jsonb,
  after_state jsonb,
  created_at timestamptz not null default now()
);

create or replace function public.prevent_audit_log_mutation()
returns trigger
language plpgsql
as $$
begin
  raise exception 'audit_log is append-only and cannot be modified or deleted.';
end;
$$;

drop trigger if exists trg_audit_log_immutable on public.audit_log;
create trigger trg_audit_log_immutable
before update or delete on public.audit_log
for each row execute function public.prevent_audit_log_mutation();

-- 11. Push subscriptions (one per device)
create table if not exists public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  endpoint text not null unique,
  p256dh text,
  auth text,
  platform text not null default 'android',
  created_at timestamptz not null default now()
);

-- 12. Notifications (in-app alerts with unique dedup_key)
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  fund_id uuid references public.funds(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  dedup_key text not null unique,
  title text not null,
  body text not null,
  read_at timestamptz,
  created_at timestamptz not null default now()
);

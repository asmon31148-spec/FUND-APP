-- Mandli Phase 3: Funds, Members, Invites, Guest Names, Rule Acceptance, Start
-- All state-changing operations go through SECURITY DEFINER functions.

alter table public.memberships
  add column if not exists requested_shares integer not null default 1
  check (requested_shares >= 1);

-- 1. Create a new fund in draft state and add the creator as approved host.
create or replace function public.create_fund(
  p_name text,
  p_instalment_paise integer,
  p_total_shares integer,
  p_due_day integer,
  p_invite_hash text,
  p_host_shares integer default 1
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_fund_id uuid;
  v_membership_id uuid;
  i integer;
begin
  if v_uid is null then
    raise exception 'Authentication required.';
  end if;
  if length(trim(coalesce(p_name, ''))) = 0 then
    raise exception 'Fund name is required.';
  end if;
  if p_instalment_paise <= 0 then
    raise exception 'Instalment must be greater than zero.';
  end if;
  if p_total_shares < 2 then
    raise exception 'A fund needs at least 2 shares.';
  end if;
  if p_due_day < 1 or p_due_day > 28 then
    raise exception 'Due day must be between 1 and 28.';
  end if;
  if p_host_shares < 1 or p_host_shares > 2 or p_host_shares > p_total_shares then
    raise exception 'Host may hold 1 or 2 shares within total shares.';
  end if;

  insert into public.funds (
    name, status, instalment_paise, total_shares, due_day, invite_hash, created_by
  )
  values (
    trim(p_name), 'draft', p_instalment_paise, p_total_shares, p_due_day, p_invite_hash, v_uid
  )
  returning id into v_fund_id;

  insert into public.memberships (
    fund_id, user_id, role, status, requested_shares, accepted_rules_at
  )
  values (
    v_fund_id, v_uid, 'host', 'approved', p_host_shares, now()
  )
  returning id into v_membership_id;

  for i in 1..p_host_shares loop
    insert into public.shares (fund_id, membership_id)
    values (v_fund_id, v_membership_id);
  end loop;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_fund_id,
    v_uid,
    'fund_created',
    jsonb_build_object(
      'name', trim(p_name),
      'instalment_paise', p_instalment_paise,
      'total_shares', p_total_shares,
      'due_day', p_due_day
    )
  );

  return v_fund_id;
end;
$$;

-- 2. Reset invite code hash (host or co-host only).
create or replace function public.reset_invite_code(
  p_fund_id uuid,
  p_new_invite_hash text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_fund_host(p_fund_id) then
    raise exception 'Only host or co-host can reset invite code.';
  end if;

  update public.funds
  set invite_hash = p_new_invite_hash,
      invite_attempts = 0
  where id = p_fund_id;
end;
$$;

-- 3. Join a draft fund using an invite code hash.
create or replace function public.join_fund_by_code(
  p_invite_hash text,
  p_share_count integer default 1,
  p_accept_rules boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_fund public.funds%rowtype;
  v_existing_id uuid;
  v_membership_id uuid;
begin
  if v_uid is null then
    raise exception 'Authentication required.';
  end if;
  if not p_accept_rules then
    raise exception 'You must accept the fund rules before joining.';
  end if;

  select * into v_fund
  from public.funds
  where invite_hash = p_invite_hash;

  if not found then
    raise exception 'Invalid invite code.';
  end if;

  if v_fund.status <> 'draft' then
    raise exception 'This fund has already started.';
  end if;

  if p_share_count < 1 or p_share_count > v_fund.max_shares_per_member then
    raise exception 'Share count must be between 1 and %.', v_fund.max_shares_per_member;
  end if;

  select id into v_existing_id
  from public.memberships
  where fund_id = v_fund.id and user_id = v_uid;

  if found then
    return v_fund.id;
  end if;

  insert into public.memberships (
    fund_id, user_id, role, status, requested_shares, accepted_rules_at
  )
  values (
    v_fund.id, v_uid, 'member', 'pending', p_share_count, now()
  )
  returning id into v_membership_id;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_fund.id,
    v_uid,
    'join_requested',
    jsonb_build_object('membership_id', v_membership_id, 'requested_shares', p_share_count)
  );

  return v_fund.id;
end;
$$;

-- 4. Approve a pending member and allocate their requested shares.
create or replace function public.approve_membership(
  p_membership_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_mem public.memberships%rowtype;
  v_fund public.funds%rowtype;
  v_used_shares integer;
  i integer;
begin
  select * into v_mem
  from public.memberships
  where id = p_membership_id;

  if not found then
    raise exception 'Membership not found.';
  end if;
  if not public.is_fund_host(v_mem.fund_id) then
    raise exception 'Only host or co-host can approve members.';
  end if;

  select * into v_fund
  from public.funds
  where id = v_mem.fund_id
  for update;

  if v_fund.status <> 'draft' then
    raise exception 'Cannot approve new members after fund has started.';
  end if;
  if v_mem.status = 'approved' then
    return;
  end if;

  select count(*) into v_used_shares
  from public.shares
  where fund_id = v_fund.id;

  if v_used_shares + v_mem.requested_shares > v_fund.total_shares then
    raise exception 'Not enough remaining shares in this fund.';
  end if;

  update public.memberships
  set status = 'approved'
  where id = v_mem.id;

  for i in 1..v_mem.requested_shares loop
    insert into public.shares (fund_id, membership_id)
    values (v_fund.id, v_mem.id);
  end loop;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_fund.id,
    auth.uid(),
    'member_approved',
    jsonb_build_object('membership_id', v_mem.id, 'shares', v_mem.requested_shares)
  );
end;
$$;

-- 5. Reject a pending member.
create or replace function public.reject_membership(
  p_membership_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_mem public.memberships%rowtype;
begin
  select * into v_mem
  from public.memberships
  where id = p_membership_id;

  if not found then
    raise exception 'Membership not found.';
  end if;
  if not public.is_fund_host(v_mem.fund_id) then
    raise exception 'Only host or co-host can reject members.';
  end if;
  if v_mem.role = 'host' then
    raise exception 'Cannot reject the host.';
  end if;

  update public.memberships
  set status = 'rejected'
  where id = v_mem.id;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_mem.fund_id,
    auth.uid(),
    'member_rejected',
    jsonb_build_object('membership_id', v_mem.id)
  );
end;
$$;

-- 6. Add a guest member (no account yet) with 1 or 2 shares.
create or replace function public.add_guest_member(
  p_fund_id uuid,
  p_guest_name text,
  p_share_count integer default 1
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_fund public.funds%rowtype;
  v_used_shares integer;
  v_membership_id uuid;
  i integer;
begin
  if not public.is_fund_host(p_fund_id) then
    raise exception 'Only host or co-host can add guest members.';
  end if;
  if length(trim(coalesce(p_guest_name, ''))) = 0 then
    raise exception 'Guest name is required.';
  end if;

  select * into v_fund
  from public.funds
  where id = p_fund_id
  for update;

  if v_fund.status <> 'draft' then
    raise exception 'Cannot add guests after fund has started.';
  end if;
  if p_share_count < 1 or p_share_count > v_fund.max_shares_per_member then
    raise exception 'Share count must be between 1 and %.', v_fund.max_shares_per_member;
  end if;

  select count(*) into v_used_shares
  from public.shares
  where fund_id = p_fund_id;

  if v_used_shares + p_share_count > v_fund.total_shares then
    raise exception 'Not enough remaining shares in this fund.';
  end if;

  insert into public.memberships (
    fund_id, guest_name, role, status, requested_shares
  )
  values (
    p_fund_id, trim(p_guest_name), 'guest', 'approved', p_share_count
  )
  returning id into v_membership_id;

  for i in 1..p_share_count loop
    insert into public.shares (fund_id, membership_id)
    values (p_fund_id, v_membership_id);
  end loop;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    p_fund_id,
    auth.uid(),
    'guest_added',
    jsonb_build_object(
      'membership_id', v_membership_id,
      'guest_name', trim(p_guest_name),
      'shares', p_share_count
    )
  );

  return v_membership_id;
end;
$$;

-- 7. Accept rules for an existing membership.
create or replace function public.accept_fund_rules(
  p_fund_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.memberships
  set accepted_rules_at = coalesce(accepted_rules_at, now())
  where fund_id = p_fund_id
    and user_id = auth.uid();

  if not found then
    raise exception 'Membership not found.';
  end if;
end;
$$;

-- 8. Start the fund: requires all shares filled and all account members accepted rules.
-- Generates all cycles, cycle 1 due payments, security deposits, and locks fund rules.
create or replace function public.start_fund(
  p_fund_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_fund public.funds%rowtype;
  v_used_shares integer;
  v_unaccepted_count integer;
  v_base_month date;
  v_cycle_id uuid;
  v_first_cycle_id uuid;
  i integer;
begin
  if not public.is_fund_host(p_fund_id) then
    raise exception 'Only host or co-host can start the fund.';
  end if;

  select * into v_fund
  from public.funds
  where id = p_fund_id
  for update;

  if v_fund.status <> 'draft' then
    raise exception 'Fund has already started.';
  end if;

  select count(*) into v_used_shares
  from public.shares
  where fund_id = p_fund_id;

  if v_used_shares <> v_fund.total_shares then
    raise exception 'All % shares must be filled before starting (% filled).',
      v_fund.total_shares, v_used_shares;
  end if;

  select count(*) into v_unaccepted_count
  from public.memberships
  where fund_id = p_fund_id
    and status = 'approved'
    and user_id is not null
    and accepted_rules_at is null;

  if v_unaccepted_count > 0 then
    raise exception 'All members must accept the rules before starting.';
  end if;

  update public.funds
  set status = 'active',
      started_at = now()
  where id = p_fund_id;

  -- Generate cycles 1..total_shares on due_day of each month
  v_base_month := date_trunc('month', (now() at time zone 'Asia/Kolkata')::date)::date;
  if extract(day from (now() at time zone 'Asia/Kolkata')::date) > v_fund.due_day then
    v_base_month := (v_base_month + interval '1 month')::date;
  end if;

  for i in 1..v_fund.total_shares loop
    insert into public.cycles (fund_id, number, due_date, status)
    values (
      p_fund_id,
      i,
      ((v_base_month + make_interval(months => i - 1)) + (v_fund.due_day - 1))::date,
      'collecting'
    )
    returning id into v_cycle_id;

    if i = 1 then
      v_first_cycle_id := v_cycle_id;
    end if;
  end loop;

  -- Seed cycle 1 payments as 'due' for every share
  insert into public.payments (fund_id, cycle_id, share_id, status, source)
  select p_fund_id, v_first_cycle_id, s.id, 'due', 'member'
  from public.shares s
  where s.fund_id = p_fund_id;

  -- Seed security deposits (one extra instalment per share)
  insert into public.deposits (fund_id, share_id, amount_paise, state)
  select p_fund_id, s.id, v_fund.instalment_paise, 'held'
  from public.shares s
  where s.fund_id = p_fund_id;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    p_fund_id,
    auth.uid(),
    'fund_started',
    jsonb_build_object(
      'total_shares', v_fund.total_shares,
      'pot_paise', v_fund.instalment_paise * v_fund.total_shares
    )
  );
end;
$$;

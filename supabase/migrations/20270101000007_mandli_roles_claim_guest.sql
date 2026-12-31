-- Mandli Phase 7 Fix: Co-host, Transfer Host, and Claim Guest Seat RPCs

-- 1. Name or remove a co-host (Host only)
create or replace function public.set_co_host(
  p_membership_id uuid,
  p_is_co_host boolean default true
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_target public.memberships%rowtype;
  v_caller_role text;
begin
  select * into v_target from public.memberships where id = p_membership_id;
  if not found then
    raise exception 'Membership not found.';
  end if;

  select role into v_caller_role
  from public.memberships
  where fund_id = v_target.fund_id and user_id = v_uid and status = 'approved';

  if v_caller_role <> 'host' then
    raise exception 'Only the host can name a co-host.';
  end if;
  if v_target.status <> 'approved' or v_target.user_id is null then
    raise exception 'Co-host must be an approved member with an account.';
  end if;
  if v_target.role = 'host' then
    raise exception 'Cannot change the host role here.';
  end if;

  update public.memberships
  set role = case when p_is_co_host then 'co_host' else 'member' end
  where id = p_membership_id;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_target.fund_id,
    v_uid,
    case when p_is_co_host then 'co_host_named' else 'co_host_removed' end,
    jsonb_build_object('membership_id', p_membership_id)
  );
end;
$$;

-- 2. Transfer host role to another approved member with an account (Host only)
create or replace function public.transfer_host(
  p_new_host_membership_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_target public.memberships%rowtype;
  v_caller public.memberships%rowtype;
begin
  select * into v_target from public.memberships where id = p_new_host_membership_id;
  if not found then
    raise exception 'Target membership not found.';
  end if;

  select * into v_caller
  from public.memberships
  where fund_id = v_target.fund_id and user_id = v_uid and status = 'approved';

  if not found or v_caller.role <> 'host' then
    raise exception 'Only the host can transfer host.';
  end if;
  if v_target.status <> 'approved' or v_target.user_id is null then
    raise exception 'New host must be an approved member with an account.';
  end if;
  if v_target.id = v_caller.id then
    return;
  end if;

  update public.memberships set role = 'co_host' where id = v_caller.id;
  update public.memberships set role = 'host' where id = v_target.id;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_target.fund_id,
    v_uid,
    'host_transferred',
    jsonb_build_object('from', v_caller.id, 'to', v_target.id)
  );
end;
$$;

-- 3. Claim a guest seat using the fund invite code, keeping all share & payment history
create or replace function public.claim_guest_seat(
  p_invite_hash text,
  p_membership_id uuid,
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
  v_guest public.memberships%rowtype;
begin
  if v_uid is null then
    raise exception 'Authentication required.';
  end if;
  if not p_accept_rules then
    raise exception 'You must accept the fund rules to claim a seat.';
  end if;

  select * into v_fund from public.funds where invite_hash = p_invite_hash;
  if not found then
    raise exception 'Invalid invite code.';
  end if;

  if exists (
    select 1 from public.memberships where fund_id = v_fund.id and user_id = v_uid
  ) then
    raise exception 'You already belong to this fund.';
  end if;

  select * into v_guest
  from public.memberships
  where id = p_membership_id and fund_id = v_fund.id and user_id is null and role = 'guest'
  for update;

  if not found then
    raise exception 'Guest seat not found or already claimed.';
  end if;

  update public.memberships
  set user_id = v_uid,
      role = 'member',
      accepted_rules_at = now()
  where id = v_guest.id;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_fund.id,
    v_uid,
    'guest_claimed',
    jsonb_build_object('membership_id', v_guest.id, 'guest_name', v_guest.guest_name)
  );

  return v_fund.id;
end;
$$;

-- 4. List unclaimed guest seats for a given invite code hash
create or replace function public.list_unclaimed_guests(
  p_invite_hash text
)
returns table (
  membership_id uuid,
  guest_name text,
  share_count integer
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_fund_id uuid;
begin
  select id into v_fund_id from public.funds where invite_hash = p_invite_hash;
  if not found then
    raise exception 'Invalid invite code.';
  end if;

  return query
  select m.id, m.guest_name, m.requested_shares
  from public.memberships m
  where m.fund_id = v_fund_id
    and m.role = 'guest'
    and m.user_id is null
    and m.status = 'approved'
  order by m.created_at;
end;
$$;

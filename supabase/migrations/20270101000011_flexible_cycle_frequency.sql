-- Orbit: Flexible cycle frequency (weekly, biweekly, monthly, custom days)

alter table public.funds
  add column if not exists cycle_frequency text not null default 'monthly'
    check (cycle_frequency in ('weekly', 'biweekly', 'monthly', 'custom')),
  add column if not exists cycle_interval_days integer
    check (cycle_interval_days is null or cycle_interval_days >= 1);

create or replace function public.create_fund(
  p_name text,
  p_instalment_paise integer,
  p_total_shares integer,
  p_due_day integer,
  p_invite_hash text,
  p_host_shares integer default 1,
  p_max_shares_per_member integer default 2,
  p_cycle_frequency text default 'monthly',
  p_cycle_interval_days integer default null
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
    raise exception 'Payment day must be between 1 and 28.';
  end if;
  if p_max_shares_per_member < 1 or p_max_shares_per_member > p_total_shares then
    raise exception 'Max shares per person must be between 1 and total shares.';
  end if;
  if p_host_shares < 1 or p_host_shares > p_max_shares_per_member then
    raise exception 'Host shares must be between 1 and %.', p_max_shares_per_member;
  end if;
  if p_cycle_frequency not in ('weekly', 'biweekly', 'monthly', 'custom') then
    raise exception 'Invalid cycle frequency.';
  end if;
  if p_cycle_frequency = 'custom' and (p_cycle_interval_days is null or p_cycle_interval_days < 1) then
    raise exception 'Custom cycle interval must be at least 1 day.';
  end if;

  insert into public.funds (
    name, status, instalment_paise, total_shares, due_day,
    max_shares_per_member, cycle_frequency, cycle_interval_days,
    invite_hash, created_by
  )
  values (
    trim(p_name), 'draft', p_instalment_paise, p_total_shares, p_due_day,
    p_max_shares_per_member, p_cycle_frequency, p_cycle_interval_days,
    p_invite_hash, v_uid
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
      'due_day', p_due_day,
      'max_shares_per_member', p_max_shares_per_member,
      'cycle_frequency', p_cycle_frequency,
      'cycle_interval_days', p_cycle_interval_days
    )
  );

  return v_fund_id;
end;
$$;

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
  v_ist_today date := (now() at time zone 'Asia/Kolkata')::date;
  v_base_month date;
  v_due_date date;
  v_interval_days integer;
  v_cycle_id uuid;
  v_first_cycle_id uuid;
  i integer;
begin
  if not public.is_fund_host(p_fund_id) then
    raise exception 'Only host or co-host can start the fund.';
  end if;

  select * into v_fund from public.funds where id = p_fund_id for update;
  if v_fund.status <> 'draft' then
    raise exception 'Fund has already started.';
  end if;

  select count(*) into v_used_shares from public.shares where fund_id = p_fund_id;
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

  v_base_month := date_trunc('month', v_ist_today)::date;
  if extract(day from v_ist_today) > v_fund.due_day then
    v_base_month := (v_base_month + interval '1 month')::date;
  end if;

  v_interval_days := case v_fund.cycle_frequency
    when 'weekly' then 7
    when 'biweekly' then 14
    when 'custom' then coalesce(v_fund.cycle_interval_days, 30)
    else 30
  end;

  for i in 1..v_fund.total_shares loop
    if v_fund.cycle_frequency = 'monthly' then
      v_due_date := ((v_base_month + make_interval(months => i - 1)) + (v_fund.due_day - 1))::date;
    else
      v_due_date := (v_ist_today + (i * v_interval_days))::date;
    end if;

    insert into public.cycles (fund_id, number, due_date, status)
    values (p_fund_id, i, v_due_date, 'collecting')
    returning id into v_cycle_id;

    if i = 1 then
      v_first_cycle_id := v_cycle_id;
    end if;
  end loop;

  insert into public.payments (fund_id, cycle_id, share_id, status, source)
  select p_fund_id, v_first_cycle_id, s.id, 'due', 'member'
  from public.shares s
  where s.fund_id = p_fund_id;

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
      'pot_paise', v_fund.instalment_paise * v_fund.total_shares,
      'cycle_frequency', v_fund.cycle_frequency
    )
  );
end;
$$;

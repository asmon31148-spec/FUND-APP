-- Orbit 2-Step Fund Delete (Host) + Month-Wise Collection Periods (v21)

-- 1. Host can delete any fund (draft, active, or completed) via soft-delete (audit_log preserved)
create or replace function public.delete_fund(
  p_fund_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_fund public.funds%rowtype;
  v_role text;
begin
  if v_uid is null then
    raise exception 'Authentication required.';
  end if;

  select * into v_fund from public.funds where id = p_fund_id for update;
  if not found or v_fund.status = 'deleted' then
    return;
  end if;

  select m.role into v_role
  from public.memberships m
  where m.fund_id = p_fund_id
    and m.user_id = v_uid
    and m.status = 'approved';

  if v_fund.status = 'draft' then
    if not public.is_fund_host(p_fund_id) then
      raise exception 'Only host or co-host can delete a draft fund.';
    end if;
  else
    if v_role <> 'host' then
      raise exception 'Only the fund host can delete an active or completed fund.';
    end if;
  end if;

  update public.funds
  set status = 'deleted',
      invite_hash = null
  where id = p_fund_id;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    p_fund_id,
    v_uid,
    'fund_deleted',
    jsonb_build_object('name', v_fund.name, 'previous_status', v_fund.status)
  );
end;
$$;

-- 2. Update start_fund() to create month-wise collection periods when duration_months >= total_shares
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
  v_duration_days integer;
  v_duration_months integer;
  v_period_count integer;
  v_due_date date;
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

  v_duration_days := coalesce(v_fund.total_duration_days, v_fund.total_shares * 30);
  v_duration_months := greatest(1, round(v_duration_days / 30.0)::integer);
  v_period_count := greatest(v_duration_months, v_fund.total_shares);

  for i in 1..v_period_count loop
    if v_duration_months > v_fund.total_shares then
      v_due_date := v_ist_today + (i * 30);
    else
      v_due_date := v_ist_today + greatest(1, round((i::numeric * v_duration_days) / v_period_count)::integer);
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
      'pot_paise', v_fund.instalment_paise * v_duration_months,
      'total_duration_days', v_duration_days,
      'collection_months', v_period_count
    )
  );
end;
$$;

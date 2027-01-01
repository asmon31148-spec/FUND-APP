-- Orbit: Fix start_fund timestamp+integer bug, allow pending members to view fund,
-- and allow host to remove a member/guest while fund is still in draft.

-- 1. Allow pending members to read the fund row so they see "Waiting approval"
drop policy if exists "funds_select_member" on public.funds;
create policy "funds_select_member"
on public.funds for select to authenticated
using (
  status <> 'deleted'
  and (
    created_by = auth.uid()
    or exists (
      select 1 from public.memberships m
      where m.fund_id = funds.id
        and m.user_id = auth.uid()
        and m.status in ('pending', 'approved')
    )
  )
);

-- 2. Fix start_fund: cast (v_base_month + make_interval(...))::date before adding integer days!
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
      v_due_date := (v_base_month + make_interval(months => i - 1))::date + (v_fund.due_day - 1);
    else
      v_due_date := v_ist_today + (i * v_interval_days);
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

-- 3. Allow host to remove a guest or non-host member while fund is still in draft
create or replace function public.remove_draft_member(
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
begin
  select * into v_mem from public.memberships where id = p_membership_id;
  if not found then
    return;
  end if;
  if not public.is_fund_host(v_mem.fund_id) then
    raise exception 'Only host or co-host can remove members.';
  end if;
  if v_mem.role = 'host' then
    raise exception 'Cannot remove the host.';
  end if;

  select * into v_fund from public.funds where id = v_mem.fund_id for update;
  if v_fund.status <> 'draft' then
    raise exception 'Cannot remove members after fund has started.';
  end if;

  delete from public.shares where membership_id = p_membership_id;
  delete from public.memberships where id = p_membership_id;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_mem.fund_id,
    auth.uid(),
    'member_removed',
    jsonb_build_object('membership_id', p_membership_id)
  );
end;
$$;

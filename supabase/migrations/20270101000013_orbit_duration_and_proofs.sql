-- Orbit: Total duration (days) divided by members, simplified payout (no guarantor block),
-- and private Supabase Storage bucket for payment screenshots.

alter table public.funds
  add column if not exists total_duration_days integer
    check (total_duration_days is null or total_duration_days >= 2);

-- 1. Update create_fund to accept total_duration_days
create or replace function public.create_fund(
  p_name text,
  p_instalment_paise integer,
  p_total_shares integer,
  p_due_day integer,
  p_invite_hash text,
  p_host_shares integer default 1,
  p_max_shares_per_member integer default 2,
  p_cycle_frequency text default 'monthly',
  p_cycle_interval_days integer default null,
  p_total_duration_days integer default null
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
  v_duration_days integer;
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
    raise exception 'A fund needs at least 2 members/shares.';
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

  v_duration_days := coalesce(
    p_total_duration_days,
    case p_cycle_frequency
      when 'weekly' then p_total_shares * 7
      when 'biweekly' then p_total_shares * 14
      when 'custom' then p_total_shares * coalesce(p_cycle_interval_days, 30)
      else p_total_shares * 30
    end
  );

  insert into public.funds (
    name, status, instalment_paise, total_shares, due_day,
    max_shares_per_member, cycle_frequency, cycle_interval_days,
    total_duration_days, invite_hash, created_by
  )
  values (
    trim(p_name), 'draft', p_instalment_paise, p_total_shares, p_due_day,
    p_max_shares_per_member, p_cycle_frequency, p_cycle_interval_days,
    v_duration_days, p_invite_hash, v_uid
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
      'total_duration_days', v_duration_days
    )
  );

  return v_fund_id;
end;
$$;

-- 2. Update start_fund to divide total_duration_days across total_shares cycles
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

  for i in 1..v_fund.total_shares loop
    v_due_date := v_ist_today + greatest(1, round((i::numeric * v_duration_days) / v_fund.total_shares)::integer);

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
      'total_duration_days', v_duration_days
    )
  );
end;
$$;

-- 3. Simplify record_payout: host can record payout immediately after draw (no guarantor block)
create or replace function public.record_payout(
  p_cycle_id uuid,
  p_reference text default 'payout'
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_cycle public.cycles%rowtype;
  v_payout public.payouts%rowtype;
begin
  select * into v_cycle from public.cycles where id = p_cycle_id for update;
  if not found then
    raise exception 'Cycle not found.';
  end if;
  if not public.is_fund_host(v_cycle.fund_id) then
    raise exception 'Only host or co-host can record payout.';
  end if;
  if v_cycle.status <> 'drawn' then
    raise exception 'Payout can only be recorded after the draw.';
  end if;

  select * into v_payout from public.payouts where cycle_id = p_cycle_id for update;

  update public.payouts
  set reference = coalesce(nullif(trim(coalesce(p_reference, '')), ''), 'paid'),
      host_marked_by = v_uid,
      host_marked_at = now()
  where id = v_payout.id;

  update public.cycles
  set status = 'paid_out'
  where id = p_cycle_id;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_cycle.fund_id,
    v_uid,
    'payout_recorded',
    jsonb_build_object(
      'cycle_id', p_cycle_id,
      'amount_paise', v_payout.amount_paise,
      'reference', coalesce(nullif(trim(coalesce(p_reference, '')), ''), 'paid')
    )
  );
end;
$$;

-- 4. Private Storage bucket for payment proof screenshots
insert into storage.buckets (id, name, public)
values ('payment-proofs', 'payment-proofs', false)
on conflict (id) do nothing;

drop policy if exists "payment_proofs_insert_member" on storage.objects;
create policy "payment_proofs_insert_member"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'payment-proofs'
  and public.is_fund_member((storage.foldername(name))[1]::uuid)
);

drop policy if exists "payment_proofs_select_member" on storage.objects;
create policy "payment_proofs_select_member"
on storage.objects for select to authenticated
using (
  bucket_id = 'payment-proofs'
  and public.is_fund_member((storage.foldername(name))[1]::uuid)
);

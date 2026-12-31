-- Mandli Phase 6: Security Deposit Ledger, Late Cover, In-App Alerts & Deduplicated Reminders

-- Enable Realtime on deposits and notifications
do $$
begin
  alter publication supabase_realtime add table public.deposits;
exception when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table public.notifications;
exception when duplicate_object then null;
end $$;

-- 1. Host applies a share's held security deposit to cover a late payment (Day 3+ late)
create or replace function public.cover_with_deposit(
  p_payment_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_pay public.payments%rowtype;
  v_dep public.deposits%rowtype;
begin
  select * into v_pay from public.payments where id = p_payment_id for update;
  if not found then
    raise exception 'Payment not found.';
  end if;
  if not public.is_fund_host(v_pay.fund_id) then
    raise exception 'Only host or co-host can apply a security deposit.';
  end if;
  if v_pay.status <> 'due' then
    raise exception 'Only due/late payments can be covered by deposit.';
  end if;

  select * into v_dep
  from public.deposits
  where share_id = v_pay.share_id
  for update;

  if not found or v_dep.state <> 'held' then
    raise exception 'No held security deposit available for this share.';
  end if;

  update public.deposits
  set state = 'applied',
      updated_at = now()
  where id = v_dep.id;

  update public.payments
  set status = 'covered_deposit',
      source = 'deposit',
      confirmed_by = v_uid,
      confirmed_at = now()
  where id = v_pay.id;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_pay.fund_id,
    v_uid,
    'payment_covered_deposit',
    jsonb_build_object('payment_id', v_pay.id, 'deposit_id', v_dep.id)
  );
end;
$$;

-- 2. Host records that the guarantor covered a late payment (after deposit is used)
create or replace function public.cover_with_guarantor(
  p_payment_id uuid,
  p_reference text default 'guarantor'
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_pay public.payments%rowtype;
begin
  select * into v_pay from public.payments where id = p_payment_id for update;
  if not found then
    raise exception 'Payment not found.';
  end if;
  if not public.is_fund_host(v_pay.fund_id) then
    raise exception 'Only host or co-host can record guarantor cover.';
  end if;
  if v_pay.status <> 'due' then
    raise exception 'Only due/late payments can be covered by guarantor.';
  end if;

  update public.payments
  set status = 'covered_guarantor',
      source = 'guarantor',
      reference = nullif(trim(coalesce(p_reference, '')), ''),
      confirmed_by = v_uid,
      confirmed_at = now()
  where id = v_pay.id;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_pay.fund_id,
    v_uid,
    'payment_covered_guarantor',
    jsonb_build_object('payment_id', v_pay.id, 'reference', trim(coalesce(p_reference, '')))
  );
end;
$$;

-- 3. Host marks a held security deposit as returned at the end of the fund
create or replace function public.return_deposit(
  p_deposit_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_dep public.deposits%rowtype;
  v_fund public.funds%rowtype;
begin
  select * into v_dep from public.deposits where id = p_deposit_id for update;
  if not found then
    raise exception 'Deposit not found.';
  end if;
  if not public.is_fund_host(v_dep.fund_id) then
    raise exception 'Only host or co-host can return deposits.';
  end if;
  if v_dep.state <> 'held' then
    raise exception 'Only held deposits can be returned.';
  end if;

  select * into v_fund from public.funds where id = v_dep.fund_id;
  if v_fund.status <> 'completed' then
    raise exception 'Deposits can be returned once the fund is completed.';
  end if;

  update public.deposits
  set state = 'returned',
      updated_at = now()
  where id = v_dep.id;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_dep.fund_id,
    v_uid,
    'deposit_returned',
    jsonb_build_object('deposit_id', v_dep.id, 'amount_paise', v_dep.amount_paise)
  );
end;
$$;

-- 4. Deduplicated daily reminder job (Asia/Kolkata).
-- Running twice on the same day inserts 0 duplicate rows thanks to dedup_key.
create or replace function public.run_daily_reminders(
  p_now_utc timestamptz default now()
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ist_now timestamp := p_now_utc at time zone 'Asia/Kolkata';
  v_ist_date date := (p_now_utc at time zone 'Asia/Kolkata')::date;
  v_ist_hour integer := extract(hour from v_ist_now);
  v_inserted integer := 0;
  v_row record;
  v_diff integer;
  v_title text;
  v_body text;
  v_key text;
begin
  for v_row in
    select
      p.cycle_id,
      p.fund_id,
      f.name as fund_name,
      f.instalment_paise,
      c.due_date,
      m.user_id as member_user_id,
      gm.user_id as guarantor_user_id
    from public.payments p
    join public.cycles c on c.id = p.cycle_id
    join public.funds f on f.id = p.fund_id
    join public.shares s on s.id = p.share_id
    join public.memberships m on m.id = s.membership_id
    left join public.memberships gm on gm.id = s.guarantor_id
    where c.status = 'collecting'
      and p.status = 'due'
      and m.user_id is not null
  loop
    v_diff := (v_ist_date - v_row.due_date);

    if v_diff = -3 then
      v_title := v_row.fund_name || ' due in 3 days';
      v_body := '₹' || (v_row.instalment_paise / 100) || ' for ' || v_row.fund_name || ' is due on ' || to_char(v_row.due_date, 'DD Mon') || '.';
      v_key := 'due_3d:' || v_row.cycle_id || ':' || v_row.member_user_id;
    elsif v_diff = -1 then
      v_title := v_row.fund_name || ' due tomorrow';
      v_body := 'Due tomorrow.';
      v_key := 'due_1d:' || v_row.cycle_id || ':' || v_row.member_user_id;
    elsif v_diff = 0 and v_ist_hour >= 10 then
      v_title := v_row.fund_name || ' due today';
      v_body := 'Due today.';
      v_key := 'due_0d:' || v_row.cycle_id || ':' || v_row.member_user_id;
    elsif v_diff in (1, 3) then
      v_title := v_row.fund_name || ' instalment late';
      v_body := 'Your instalment is late.';
      v_key := 'late_' || v_diff || 'd:' || v_row.cycle_id || ':' || v_row.member_user_id;
    else
      continue;
    end if;

    insert into public.notifications (fund_id, user_id, dedup_key, title, body)
    values (v_row.fund_id, v_row.member_user_id, v_key, v_title, v_body)
    on conflict (dedup_key) do nothing;

    if found then
      v_inserted := v_inserted + 1;
    end if;

    -- On Day 1 and Day 3 late, also notify the guarantor
    if v_diff in (1, 3) and v_row.guarantor_user_id is not null then
      insert into public.notifications (fund_id, user_id, dedup_key, title, body)
      values (
        v_row.fund_id,
        v_row.guarantor_user_id,
        'guarantor_' || v_key || ':' || v_row.guarantor_user_id,
        v_row.fund_name || ' guarantor alert',
        'A share you guarantee is ' || v_diff || ' day(s) late.'
      )
      on conflict (dedup_key) do nothing;

      if found then
        v_inserted := v_inserted + 1;
      end if;
    end if;
  end loop;

  return v_inserted;
end;
$$;

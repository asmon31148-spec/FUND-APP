-- Mandli Phase 5: Unbiased Draw, Guarantor Acceptance, Payout & Cycle Advancement
-- Implements run_draw exactly per Section 09.

-- Enable Realtime on draws and payouts
do $$
begin
  alter publication supabase_realtime add table public.draws;
exception when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table public.payouts;
exception when duplicate_object then null;
end $$;

-- Helper: unbiased 32-bit unsigned random integer in [0, 2^32 - 1] using pgcrypto
create or replace function public.secure_random_u32()
returns bigint
language plpgsql
as $$
declare
  v_bytes bytea := extensions.gen_random_bytes(4);
  v_val bigint := 0;
  i integer;
begin
  for i in 0..3 loop
    v_val := (v_val * 256) + get_byte(v_bytes, i);
  end loop;
  return v_val;
end;
$$;

-- 1. run_draw(p_cycle_id): one atomic database transaction, no redraws, no bias.
create or replace function public.run_draw(
  p_cycle_id uuid
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_cycle public.cycles%rowtype;
  v_fund public.funds%rowtype;
  v_unpaid_count integer;
  v_eligible uuid[];
  v_n bigint;
  v_limit bigint;
  v_r bigint;
  v_winner_share_id uuid;
begin
  -- Lock the cycle row first
  select * into v_cycle
  from public.cycles
  where id = p_cycle_id
  for update;

  if not found then
    raise exception 'Cycle not found.';
  end if;

  if not public.is_fund_host(v_cycle.fund_id) then
    raise exception 'Only host or co-host can run the draw.';
  end if;

  if v_cycle.status <> 'collecting' then
    raise exception 'Draw already completed or cycle is not collecting.';
  end if;

  if exists (select 1 from public.draws where cycle_id = p_cycle_id) then
    raise exception 'A draw already exists for this cycle.';
  end if;

  -- Require every share in this cycle is confirmed or covered
  select count(*) into v_unpaid_count
  from public.payments
  where cycle_id = p_cycle_id
    and status not in ('confirmed', 'covered_deposit', 'covered_guarantor');

  if v_unpaid_count > 0 then
    raise exception 'Draw is locked until all % unpaid shares are confirmed or covered.', v_unpaid_count;
  end if;

  select array_agg(s.id order by s.created_at, s.id)
  into v_eligible
  from public.shares s
  where s.fund_id = v_cycle.fund_id
    and s.won_cycle_id is null;

  v_n := coalesce(array_length(v_eligible, 1), 0);
  if v_n <= 0 then
    raise exception 'No eligible shares remain for this draw.';
  end if;

  -- Rejection sampling to eliminate modulo bias: r < floor(2^32 / n) * n
  v_limit := (4294967296::bigint / v_n) * v_n;
  loop
    v_r := public.secure_random_u32();
    exit when v_r < v_limit;
  end loop;

  v_winner_share_id := v_eligible[(v_r % v_n) + 1];

  insert into public.draws (fund_id, cycle_id, share_id, eligible_ids, drawn_by)
  values (v_cycle.fund_id, p_cycle_id, v_winner_share_id, v_eligible, v_uid);

  update public.shares
  set won_cycle_id = p_cycle_id
  where id = v_winner_share_id;

  update public.cycles
  set status = 'drawn'
  where id = p_cycle_id;

  select * into v_fund from public.funds where id = v_cycle.fund_id;

  insert into public.payouts (fund_id, cycle_id, amount_paise)
  values (v_cycle.fund_id, p_cycle_id, v_fund.instalment_paise * v_fund.total_shares);

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_cycle.fund_id,
    v_uid,
    'draw_completed',
    jsonb_build_object(
      'cycle_id', p_cycle_id,
      'cycle_number', v_cycle.number,
      'winner_share_id', v_winner_share_id,
      'eligible_count', v_n
    )
  );

  return v_winner_share_id;
end;
$$;

-- 2. Guarantor taps Accept before payout (another approved member of the same fund)
create or replace function public.accept_guarantor(
  p_cycle_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_draw public.draws%rowtype;
  v_winner_share public.shares%rowtype;
  v_guarantor_mem public.memberships%rowtype;
begin
  select * into v_draw from public.draws where cycle_id = p_cycle_id;
  if not found then
    raise exception 'Draw not found for this cycle.';
  end if;

  select * into v_winner_share from public.shares where id = v_draw.share_id;

  select * into v_guarantor_mem
  from public.memberships
  where fund_id = v_draw.fund_id
    and user_id = v_uid
    and status = 'approved';

  if not found then
    raise exception 'Only an approved member of this fund can act as guarantor.';
  end if;

  if v_guarantor_mem.id = v_winner_share.membership_id then
    raise exception 'You cannot be your own guarantor.';
  end if;

  update public.shares
  set guarantor_id = v_guarantor_mem.id
  where id = v_winner_share.id;

  update public.payouts
  set guarantor_accepted_at = now()
  where cycle_id = p_cycle_id;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_draw.fund_id,
    v_uid,
    'guarantor_accepted',
    jsonb_build_object('cycle_id', p_cycle_id, 'guarantor_membership_id', v_guarantor_mem.id)
  );
end;
$$;

-- 3. Host records payout after guarantor has accepted
create or replace function public.record_payout(
  p_cycle_id uuid,
  p_reference text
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
  if length(trim(coalesce(p_reference, ''))) = 0 then
    raise exception 'Payout reference is required.';
  end if;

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
  if v_payout.guarantor_accepted_at is null then
    raise exception 'Guarantor must tap Accept before payout.';
  end if;

  update public.payouts
  set reference = trim(p_reference),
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
      'reference', trim(p_reference)
    )
  );
end;
$$;

-- 4. Winner acknowledges receipt (or host for a guest winner); closes cycle & opens next
create or replace function public.acknowledge_payout(
  p_cycle_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_cycle public.cycles%rowtype;
  v_draw public.draws%rowtype;
  v_winner_share public.shares%rowtype;
  v_winner_mem public.memberships%rowtype;
  v_next_cycle public.cycles%rowtype;
begin
  select * into v_cycle from public.cycles where id = p_cycle_id for update;
  if not found then
    raise exception 'Cycle not found.';
  end if;
  if v_cycle.status <> 'paid_out' then
    raise exception 'Payout must be recorded by host before acknowledging.';
  end if;

  select * into v_draw from public.draws where cycle_id = p_cycle_id;
  select * into v_winner_share from public.shares where id = v_draw.share_id;
  select * into v_winner_mem from public.memberships where id = v_winner_share.membership_id;

  if v_winner_mem.user_id is not null then
    if v_winner_mem.user_id <> v_uid then
      raise exception 'Only the cycle winner can acknowledge receipt.';
    end if;
  else
    if not public.is_fund_host(v_cycle.fund_id) then
      raise exception 'Host must acknowledge on behalf of a guest winner.';
    end if;
  end if;

  update public.payouts
  set winner_acknowledged_at = now()
  where cycle_id = p_cycle_id;

  update public.cycles
  set status = 'closed'
  where id = p_cycle_id;

  -- Open next cycle if one exists, otherwise mark fund completed
  select * into v_next_cycle
  from public.cycles
  where fund_id = v_cycle.fund_id
    and number = v_cycle.number + 1;

  if found then
    insert into public.payments (fund_id, cycle_id, share_id, status, source)
    select v_cycle.fund_id, v_next_cycle.id, s.id, 'due', 'member'
    from public.shares s
    where s.fund_id = v_cycle.fund_id
    on conflict (cycle_id, share_id) do nothing;
  else
    update public.funds
    set status = 'completed'
    where id = v_cycle.fund_id;
  end if;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_cycle.fund_id,
    v_uid,
    'payout_acknowledged',
    jsonb_build_object('cycle_id', p_cycle_id, 'cycle_number', v_cycle.number)
  );
end;
$$;

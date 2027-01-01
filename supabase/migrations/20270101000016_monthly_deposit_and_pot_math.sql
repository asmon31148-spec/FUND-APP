-- Orbit Monthly Deposit & Winner Pot Math (v16):
-- instalment_paise = monthly deposit per share.
-- duration_months = greatest(1, round(effective_duration_days / 30.0))
-- pot_paise per winner = instalment_paise * duration_months
-- total_pool_paise = pot_paise * total_shares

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
  v_duration_days integer;
  v_duration_months integer;
  v_pot_paise integer;
begin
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
  v_duration_days := coalesce(v_fund.total_duration_days, v_fund.total_shares * 30);
  v_duration_months := greatest(1, round(v_duration_days / 30.0)::integer);
  v_pot_paise := v_fund.instalment_paise * v_duration_months;

  insert into public.payouts (fund_id, cycle_id, amount_paise)
  values (v_cycle.fund_id, p_cycle_id, v_pot_paise);

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_cycle.fund_id,
    v_uid,
    'draw_completed',
    jsonb_build_object(
      'cycle_id', p_cycle_id,
      'cycle_number', v_cycle.number,
      'winner_share_id', v_winner_share_id,
      'eligible_count', v_n,
      'pot_paise', v_pot_paise
    )
  );

  return v_winner_share_id;
end;
$$;

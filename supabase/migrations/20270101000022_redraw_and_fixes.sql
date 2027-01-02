-- Orbit Draw Redraw on Winner Decline (v22)
-- Allows host/co-host to cancel a drawn winner who declined and immediately redraw
-- from remaining eligible shares in that cycle (excluding declined shares for this cycle only).

create table if not exists public.declined_draws (
  id uuid primary key default gen_random_uuid(),
  fund_id uuid not null references public.funds(id) on delete cascade,
  cycle_id uuid not null references public.cycles(id) on delete cascade,
  share_id uuid not null references public.shares(id) on delete cascade,
  membership_id uuid not null references public.memberships(id) on delete cascade,
  declined_by uuid references public.profiles(id),
  reason text not null default 'Winner declined',
  created_at timestamptz not null default now()
);

create index if not exists idx_declined_draws_cycle_id
  on public.declined_draws (cycle_id, created_at);

alter table public.declined_draws enable row level security;

drop policy if exists "declined_draws_select_member" on public.declined_draws;
create policy "declined_draws_select_member"
on public.declined_draws for select to authenticated
using (public.is_fund_member(fund_id));

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'declined_draws'
  ) then
    alter publication supabase_realtime add table public.declined_draws;
  end if;
end $$;

-- Host or co-host cancels current drawn winner (before payout is sent) and draws again
create or replace function public.redraw_cycle(
  p_cycle_id uuid,
  p_reason text default 'Winner declined'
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
  v_draw public.draws%rowtype;
  v_payout public.payouts%rowtype;
  v_declined_share public.shares%rowtype;
  v_clean_reason text := coalesce(nullif(trim(coalesce(p_reason, '')), ''), 'Winner declined');
  v_eligible uuid[];
  v_n bigint;
  v_limit bigint;
  v_r bigint;
  v_new_winner_share_id uuid;
  v_duration_days integer;
  v_duration_months integer;
  v_pot_paise integer;
begin
  if v_uid is null then
    raise exception 'Authentication required.';
  end if;

  select * into v_cycle from public.cycles where id = p_cycle_id for update;
  if not found then
    raise exception 'Cycle not found.';
  end if;
  if not public.is_fund_host(v_cycle.fund_id) then
    raise exception 'Only host or co-host can redraw.';
  end if;
  if v_cycle.status <> 'drawn' then
    raise exception 'Redraw is only available after a draw and before payout is recorded.';
  end if;

  select * into v_payout from public.payouts where cycle_id = p_cycle_id for update;
  if found and v_payout.host_marked_at is not null then
    raise exception 'Cannot redraw after payout has been recorded.';
  end if;

  select * into v_draw from public.draws where cycle_id = p_cycle_id for update;
  if not found then
    raise exception 'No draw found for this cycle.';
  end if;

  select * into v_declined_share from public.shares where id = v_draw.share_id for update;

  -- Record declined winner for this cycle (remains eligible in later cycles)
  insert into public.declined_draws (fund_id, cycle_id, share_id, membership_id, declined_by, reason)
  values (v_cycle.fund_id, p_cycle_id, v_draw.share_id, v_declined_share.membership_id, v_uid, v_clean_reason);

  -- Check remaining eligible shares in this cycle (not yet won AND not declined in this cycle)
  select array_agg(s.id order by s.created_at, s.id)
  into v_eligible
  from public.shares s
  where s.fund_id = v_cycle.fund_id
    and s.won_cycle_id is null
    and not exists (
      select 1 from public.declined_draws dd
      where dd.cycle_id = p_cycle_id and dd.share_id = s.id
    );

  v_n := coalesce(array_length(v_eligible, 1), 0);
  if v_n <= 0 then
    raise exception 'No other eligible shares remain to redraw in this cycle.';
  end if;

  -- Release previous winner share so they stay eligible in later cycles
  update public.shares set won_cycle_id = null where id = v_draw.share_id;
  delete from public.payouts where cycle_id = p_cycle_id;
  delete from public.draws where cycle_id = p_cycle_id;

  -- Unbiased CSPRNG rejection sampling
  v_limit := (4294967296::bigint / v_n) * v_n;
  loop
    v_r := public.secure_random_u32();
    exit when v_r < v_limit;
  end loop;

  v_new_winner_share_id := v_eligible[(v_r % v_n) + 1];

  insert into public.draws (fund_id, cycle_id, share_id, eligible_ids, drawn_by)
  values (v_cycle.fund_id, p_cycle_id, v_new_winner_share_id, v_eligible, v_uid);

  update public.shares set won_cycle_id = p_cycle_id where id = v_new_winner_share_id;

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
    'draw_declined_redraw',
    jsonb_build_object(
      'cycle_id', p_cycle_id,
      'cycle_number', v_cycle.number,
      'declined_share_id', v_draw.share_id,
      'new_winner_share_id', v_new_winner_share_id,
      'reason', v_clean_reason,
      'eligible_count', v_n
    )
  );

  return v_new_winner_share_id;
end;
$$;

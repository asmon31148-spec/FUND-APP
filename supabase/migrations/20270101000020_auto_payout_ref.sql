-- Orbit Auto-Generated Trackable Payout Reference (v20)
-- If p_reference is omitted or blank, generates ORB-C<cycle_number>-<4HEX>.

create or replace function public.record_payout(
  p_cycle_id uuid,
  p_reference text default null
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
  v_ref text;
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

  v_ref := nullif(trim(coalesce(p_reference, '')), '');
  if v_ref is null then
    v_ref := 'ORB-C' || v_cycle.number::text || '-' ||
      upper(substr(encode(extensions.gen_random_bytes(2), 'hex'), 1, 4));
  end if;

  update public.payouts
  set reference = v_ref,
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
      'reference', v_ref
    )
  );
end;
$$;

-- Mandli Phase 4: Payments, Confirmation, Rejection, Reversal & Realtime
-- All writes go through checked SECURITY DEFINER database functions.

-- Enable Realtime on core ledger tables
do $$
begin
  alter publication supabase_realtime add table public.payments;
exception when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table public.cycles;
exception when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table public.audit_log;
exception when duplicate_object then null;
end $$;

-- 1. Member (or host for a guest) claims a payment with reference number
create or replace function public.claim_payment(
  p_cycle_id uuid,
  p_share_id uuid,
  p_reference text,
  p_proof_path text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_cycle public.cycles%rowtype;
  v_share public.shares%rowtype;
  v_mem public.memberships%rowtype;
  v_pay public.payments%rowtype;
begin
  if v_uid is null then
    raise exception 'Authentication required.';
  end if;
  if length(trim(coalesce(p_reference, ''))) = 0 then
    raise exception 'Payment reference number is required.';
  end if;

  select * into v_cycle from public.cycles where id = p_cycle_id;
  if not found then
    raise exception 'Cycle not found.';
  end if;
  if v_cycle.status <> 'collecting' then
    raise exception 'This cycle is no longer collecting payments.';
  end if;

  select * into v_share from public.shares where id = p_share_id and fund_id = v_cycle.fund_id;
  if not found then
    raise exception 'Share not found.';
  end if;

  select * into v_mem from public.memberships where id = v_share.membership_id;
  if v_mem.user_id <> v_uid and not public.is_fund_host(v_cycle.fund_id) then
    raise exception 'You can only claim your own share payment.';
  end if;

  select * into v_pay
  from public.payments
  where cycle_id = p_cycle_id and share_id = p_share_id
  for update;

  if not found then
    raise exception 'Payment row not found.';
  end if;
  if v_pay.status not in ('due', 'reversed') then
    raise exception 'Payment cannot be claimed in its current state.';
  end if;

  update public.payments
  set status = 'claimed',
      source = 'member',
      reference = trim(p_reference),
      proof_path = p_proof_path,
      rejection_reason = null
  where id = v_pay.id;

  insert into public.audit_log (fund_id, actor, action, before_state, after_state)
  values (
    v_cycle.fund_id,
    v_uid,
    'payment_claimed',
    jsonb_build_object('payment_id', v_pay.id, 'status', v_pay.status),
    jsonb_build_object('payment_id', v_pay.id, 'status', 'claimed', 'reference', trim(p_reference))
  );
end;
$$;

-- 2. Host or co-host confirms a payment (with self-confirm guard)
create or replace function public.confirm_payment(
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
  v_share public.shares%rowtype;
  v_mem public.memberships%rowtype;
  v_other_host_exists boolean;
  v_source text := 'member';
begin
  select * into v_pay from public.payments where id = p_payment_id for update;
  if not found then
    raise exception 'Payment not found.';
  end if;
  if not public.is_fund_host(v_pay.fund_id) then
    raise exception 'Only host or co-host can confirm payments.';
  end if;

  select * into v_share from public.shares where id = v_pay.share_id;
  select * into v_mem from public.memberships where id = v_share.membership_id;

  if v_pay.status <> 'claimed' and not (v_mem.user_id is null and v_pay.status = 'due') then
    raise exception 'Payment must be claimed before confirming.';
  end if;

  -- Self-confirmation guard (Section 03)
  if v_mem.user_id = v_uid then
    select exists (
      select 1 from public.memberships m
      where m.fund_id = v_pay.fund_id
        and m.status = 'approved'
        and m.role in ('host', 'co_host')
        and m.user_id is not null
        and m.user_id <> v_uid
    ) into v_other_host_exists;

    if v_other_host_exists then
      raise exception 'Another host or co-host must confirm your own payment.';
    end if;
    v_source := 'self_confirmed';
  end if;

  update public.payments
  set status = 'confirmed',
      source = v_source,
      confirmed_by = v_uid,
      confirmed_at = now(),
      rejection_reason = null
  where id = v_pay.id;

  insert into public.audit_log (fund_id, actor, action, before_state, after_state)
  values (
    v_pay.fund_id,
    v_uid,
    'payment_confirmed',
    jsonb_build_object('payment_id', v_pay.id, 'status', v_pay.status),
    jsonb_build_object('payment_id', v_pay.id, 'status', 'confirmed', 'source', v_source)
  );
end;
$$;

-- 3. Host or co-host rejects a claimed payment with a reason
create or replace function public.reject_payment(
  p_payment_id uuid,
  p_reason text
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
  if length(trim(coalesce(p_reason, ''))) = 0 then
    raise exception 'A reason is required to reject a payment.';
  end if;

  select * into v_pay from public.payments where id = p_payment_id for update;
  if not found then
    raise exception 'Payment not found.';
  end if;
  if not public.is_fund_host(v_pay.fund_id) then
    raise exception 'Only host or co-host can reject payments.';
  end if;
  if v_pay.status <> 'claimed' then
    raise exception 'Only claimed payments can be rejected.';
  end if;

  update public.payments
  set status = 'due',
      rejection_reason = trim(p_reason)
  where id = v_pay.id;

  insert into public.audit_log (fund_id, actor, action, before_state, after_state)
  values (
    v_pay.fund_id,
    v_uid,
    'payment_rejected',
    jsonb_build_object('payment_id', v_pay.id, 'status', v_pay.status),
    jsonb_build_object('payment_id', v_pay.id, 'status', 'due', 'reason', trim(p_reason))
  );
end;
$$;

-- 4. Host or co-host reverses a confirmed payment (append-only audit trail)
create or replace function public.reverse_payment(
  p_payment_id uuid,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_pay public.payments%rowtype;
  v_cycle public.cycles%rowtype;
begin
  if length(trim(coalesce(p_reason, ''))) = 0 then
    raise exception 'A reason is required to reverse a payment.';
  end if;

  select * into v_pay from public.payments where id = p_payment_id for update;
  if not found then
    raise exception 'Payment not found.';
  end if;
  if not public.is_fund_host(v_pay.fund_id) then
    raise exception 'Only host or co-host can reverse payments.';
  end if;

  select * into v_cycle from public.cycles where id = v_pay.cycle_id;
  if v_cycle.status <> 'collecting' then
    raise exception 'Cannot reverse a payment after the cycle draw.';
  end if;
  if v_pay.status not in ('confirmed', 'covered_deposit', 'covered_guarantor') then
    raise exception 'Only confirmed or covered payments can be reversed.';
  end if;

  update public.payments
  set status = 'due',
      source = 'reversal',
      rejection_reason = trim(p_reason),
      confirmed_by = null,
      confirmed_at = null
  where id = v_pay.id;

  insert into public.audit_log (fund_id, actor, action, before_state, after_state)
  values (
    v_pay.fund_id,
    v_uid,
    'payment_reversed',
    jsonb_build_object('payment_id', v_pay.id, 'status', v_pay.status),
    jsonb_build_object('payment_id', v_pay.id, 'status', 'due', 'reason', trim(p_reason))
  );
end;
$$;

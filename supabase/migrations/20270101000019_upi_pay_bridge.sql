-- Orbit Optional UPI Pay Bridge (v19):
-- 100% additive & nullable: existing funds without host_upi_id continue unchanged.

-- 1. Optional host UPI details on funds
alter table public.funds
  add column if not exists host_upi_id text,
  add column if not exists host_payee_name text,
  add column if not exists host_qr_path text;

-- 2. Claim timestamp + UPI sources + per-fund unique reference guard on payments
alter table public.payments
  add column if not exists claimed_at timestamptz;

alter table public.payments
  drop constraint if exists payments_source_check;

alter table public.payments
  add constraint payments_source_check
  check (source in ('member', 'upi_link', 'qr', 'deposit', 'guarantor', 'self_confirmed', 'reversal'));

create unique index if not exists idx_payments_fund_unique_ref
  on public.payments (fund_id, lower(trim(reference)))
  where reference is not null
    and length(trim(reference)) > 0
    and lower(trim(reference)) not in ('screenshot', 'added by host', 'paid', 'manual')
    and status <> 'reversed';

-- 3. Private storage bucket for host QR codes (only fund members can read, only host/co-host can upload)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('upi-qrs', 'upi-qrs', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
set public = false,
    file_size_limit = 5242880,
    allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp'];

drop policy if exists "upi_qrs_insert_host" on storage.objects;
create policy "upi_qrs_insert_host"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'upi-qrs'
  and owner = auth.uid()
  and array_length(storage.foldername(name), 1) = 1
  and (storage.foldername(name))[1] ~ '^[0-9a-fA-F-]{36}$'
  and public.is_fund_host(((storage.foldername(name))[1])::uuid)
);

drop policy if exists "upi_qrs_select_member" on storage.objects;
create policy "upi_qrs_select_member"
on storage.objects for select to authenticated
using (
  bucket_id = 'upi-qrs'
  and array_length(storage.foldername(name), 1) = 1
  and (storage.foldername(name))[1] ~ '^[0-9a-fA-F-]{36}$'
  and public.is_fund_member(((storage.foldername(name))[1])::uuid)
);

-- 4. Host / co-host RPC to save or clear UPI Pay Bridge details (audited + notifies members)
create or replace function public.update_host_upi_details(
  p_fund_id uuid,
  p_upi_id text,
  p_payee_name text,
  p_qr_path text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_fund public.funds%rowtype;
  v_upi text := nullif(trim(coalesce(p_upi_id, '')), '');
  v_name text := nullif(trim(coalesce(p_payee_name, '')), '');
  v_qr text := nullif(trim(coalesce(p_qr_path, '')), '');
begin
  if v_uid is null then
    raise exception 'Authentication required.';
  end if;
  if not public.is_fund_host(p_fund_id) then
    raise exception 'Only host or co-host can update UPI payment details.';
  end if;

  select * into v_fund from public.funds where id = p_fund_id for update;
  if not found then
    raise exception 'Fund not found.';
  end if;

  if v_upi is not null then
    if v_upi !~ '^[a-zA-Z0-9._-]{2,}@[a-zA-Z0-9]{2,}$' then
      raise exception 'Enter a valid UPI ID (for example, name@bank).';
    end if;
    if v_name is null then
      raise exception 'Payee display name is required with a UPI ID.';
    end if;
  end if;

  if v_qr is not null and v_qr !~ ('^' || p_fund_id::text || '/qr-[0-9]+\.(jpg|jpeg|png|webp)$') then
    raise exception 'Invalid QR image path.';
  end if;

  update public.funds
  set host_upi_id = v_upi,
      host_payee_name = v_name,
      host_qr_path = v_qr
  where id = p_fund_id;

  insert into public.audit_log (fund_id, actor, action, before_state, after_state)
  values (
    p_fund_id,
    v_uid,
    'host_upi_updated',
    jsonb_build_object(
      'host_upi_id', v_fund.host_upi_id,
      'host_payee_name', v_fund.host_payee_name
    ),
    jsonb_build_object(
      'host_upi_id', v_upi,
      'host_payee_name', v_name,
      'has_qr', v_qr is not null
    )
  );

  -- Notify all approved account members when payment details change
  insert into public.notifications (fund_id, user_id, dedup_key, title, body)
  select
    p_fund_id,
    m.user_id,
    'upi-changed-' || p_fund_id::text || '-' || m.user_id::text || '-' || extract(epoch from now())::bigint::text,
    v_fund.name || ': Payment details updated',
    case
      when v_upi is null then 'Host cleared the UPI Pay Bridge details.'
      else 'Host updated UPI ID to ' || v_upi || ' (' || v_name || '). Verify before paying.'
    end
  from public.memberships m
  where m.fund_id = p_fund_id
    and m.status = 'approved'
    and m.user_id is not null
    and m.user_id <> v_uid;
end;
$$;

-- 5. Update claim_payment to accept optional p_source ('member', 'upi_link', 'qr') and set claimed_at
create or replace function public.claim_payment(
  p_cycle_id uuid,
  p_share_id uuid,
  p_reference text,
  p_proof_path text default null,
  p_source text default 'member'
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
  v_clean_ref text := trim(coalesce(p_reference, ''));
  v_clean_proof text := nullif(trim(coalesce(p_proof_path, '')), '');
  v_clean_source text := case when p_source in ('upi_link', 'qr', 'member') then p_source else 'member' end;
  v_expected_prefix text;
begin
  if v_uid is null then
    raise exception 'Authentication required.';
  end if;
  if length(v_clean_ref) = 0 and v_clean_proof is null then
    raise exception 'Payment reference or screenshot is required.';
  end if;

  select * into v_cycle from public.cycles where id = p_cycle_id;
  if not found then
    raise exception 'Cycle not found.';
  end if;
  if v_cycle.status <> 'collecting' then
    raise exception 'This cycle is no longer collecting payments.';
  end if;

  select * into v_share
  from public.shares
  where id = p_share_id and fund_id = v_cycle.fund_id;
  if not found then
    raise exception 'Share not found.';
  end if;

  select * into v_mem from public.memberships where id = v_share.membership_id;

  if v_mem.user_id is distinct from v_uid and not public.is_fund_host(v_cycle.fund_id) then
    raise exception 'You can only claim your own share payment.';
  end if;

  if v_clean_proof is not null then
    v_expected_prefix := v_cycle.fund_id::text || '/' || p_cycle_id::text || '-' || p_share_id::text;
    if v_clean_proof !~ ('^' || v_expected_prefix || '(-[0-9]+)?\.(jpg|jpeg|png|webp)$') then
      raise exception 'Invalid payment proof path.';
    end if;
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
      source = v_clean_source,
      reference = case when length(v_clean_ref) > 0 then v_clean_ref else 'screenshot' end,
      proof_path = v_clean_proof,
      claimed_at = now(),
      rejection_reason = null
  where id = v_pay.id;

  insert into public.audit_log (fund_id, actor, action, before_state, after_state)
  values (
    v_cycle.fund_id,
    v_uid,
    'payment_claimed',
    jsonb_build_object('payment_id', v_pay.id, 'status', v_pay.status),
    jsonb_build_object(
      'payment_id', v_pay.id,
      'status', 'claimed',
      'source', v_clean_source,
      'reference', case when length(v_clean_ref) > 0 then v_clean_ref else 'screenshot' end,
      'has_proof', v_clean_proof is not null
    )
  );
end;
$$;

-- Orbit Security Remediation (P0/P1):
-- 1. Remove direct client UPDATE policies on funds and memberships (route all edits via SECURITY DEFINER RPCs).
-- 2. Fix NULL user_id comparison in claim_payment() using IS DISTINCT FROM and validate proof_path.
-- 3. Restrict run_daily_reminders() execution to service_role only.
-- 4. Lock down payment-proofs storage bucket (5 MB limit, image MIME types, owner/host-scoped reads, scoped inserts).

-- ============================================================================
-- 3.1: Prevent direct client UPDATE on funds (blocks direct activation/tampering)
-- ============================================================================
drop policy if exists "funds_update_host_draft" on public.funds;
drop policy if exists "funds_insert_creator" on public.funds;

-- ============================================================================
-- 3.2: Prevent direct client UPDATE on memberships (blocks co-host escalation)
-- ============================================================================
drop policy if exists "memberships_update_host" on public.memberships;

-- ============================================================================
-- 3.3 & 4: Fix NULL user_id comparison in claim_payment() & validate proof_path
-- ============================================================================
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
  v_clean_ref text := trim(coalesce(p_reference, ''));
  v_clean_proof text := nullif(trim(coalesce(p_proof_path, '')), '');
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

  -- NULL-safe check: guest memberships have user_id IS NULL, so IS DISTINCT FROM
  -- evaluates to TRUE when v_uid is non-null, blocking non-host members from
  -- claiming an unclaimed guest share.
  if v_mem.user_id is distinct from v_uid and not public.is_fund_host(v_cycle.fund_id) then
    raise exception 'You can only claim your own share payment.';
  end if;

  -- Validate proof_path against expected fund/cycle/share prefix & image extension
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
      source = 'member',
      reference = case when length(v_clean_ref) > 0 then v_clean_ref else 'screenshot' end,
      proof_path = v_clean_proof,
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
      'reference', case when length(v_clean_ref) > 0 then v_clean_ref else 'screenshot' end,
      'has_proof', v_clean_proof is not null
    )
  );
end;
$$;

-- ============================================================================
-- 3.4: Restrict run_daily_reminders() to service_role only
-- ============================================================================
revoke all on function public.run_daily_reminders(timestamptz) from public, anon, authenticated;
grant execute on function public.run_daily_reminders(timestamptz) to service_role;

-- ============================================================================
-- 4: Harden payment-proofs storage bucket & policies
-- ============================================================================
update storage.buckets
set public = false,
    file_size_limit = 5242880, -- 5 MB
    allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp']
where id = 'payment-proofs';

drop policy if exists "payment_proofs_insert_member" on storage.objects;
create policy "payment_proofs_insert_member"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'payment-proofs'
  and owner = auth.uid()
  and array_length(storage.foldername(name), 1) = 1
  and (storage.foldername(name))[1] ~ '^[0-9a-fA-F-]{36}$'
  and public.is_fund_member(((storage.foldername(name))[1])::uuid)
  and exists (
    select 1
    from public.shares s
    join public.memberships m on m.id = s.membership_id
    where s.fund_id = ((storage.foldername(name))[1])::uuid
      and (
        m.user_id = auth.uid()
        or public.is_fund_host(s.fund_id)
      )
      and name ~ ('^' || s.fund_id::text || '/[0-9a-fA-F-]{36}-' || s.id::text || '(-[0-9]+)?\.(jpg|jpeg|png|webp)$')
  )
);

-- Only host/co-host OR the uploader (owner) can read payment proof screenshots.
drop policy if exists "payment_proofs_select_member" on storage.objects;
drop policy if exists "payment_proofs_select_host_or_owner" on storage.objects;
create policy "payment_proofs_select_host_or_owner"
on storage.objects for select to authenticated
using (
  bucket_id = 'payment-proofs'
  and array_length(storage.foldername(name), 1) = 1
  and (storage.foldername(name))[1] ~ '^[0-9a-fA-F-]{36}$'
  and (
    owner = auth.uid()
    or public.is_fund_host(((storage.foldername(name))[1])::uuid)
  )
);

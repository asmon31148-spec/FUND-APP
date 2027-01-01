-- Orbit Security Remediation Adversarial & Positive SQL Tests
-- Run in Supabase SQL Editor or psql. Everything runs inside a transaction and rolls back.
-- Note: Negative assertions record v_blocked := true inside an inner BEGIN..EXCEPTION block
-- and raise FAIL *outside* that block so a test's own FAIL exception is never swallowed.

begin;

-- ============================================================================
-- Seed fixtures (superuser / postgres context before switching roles)
-- ============================================================================
insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'host@orbit.test', '{"display_name":"Host"}'),
  ('22222222-2222-2222-2222-222222222222', 'cohost@orbit.test', '{"display_name":"CoHost"}'),
  ('33333333-3333-3333-3333-333333333333', 'member@orbit.test', '{"display_name":"Member"}'),
  ('55555555-5555-5555-5555-555555555555', 'member2@orbit.test', '{"display_name":"Member2"}')
on conflict (id) do nothing;

-- Fund A (active-like fixture with cycle & payments for claim/storage tests)
insert into public.funds (id, name, status, instalment_paise, total_shares, due_day, created_by)
values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Audit Fund A', 'draft', 50000, 4, 5, '11111111-1111-1111-1111-111111111111');

insert into public.memberships (id, fund_id, user_id, guest_name, role, status, accepted_rules_at)
values
  ('11111111-aaaa-aaaa-aaaa-111111111111', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-1111-1111-1111-111111111111', null, 'host', 'approved', now()),
  ('22222222-aaaa-aaaa-aaaa-222222222222', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '22222222-2222-2222-2222-222222222222', null, 'co_host', 'approved', now()),
  ('33333333-aaaa-aaaa-aaaa-333333333333', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '33333333-3333-3333-3333-333333333333', null, 'member', 'approved', now()),
  ('44444444-aaaa-aaaa-aaaa-444444444444', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', null, 'Guest', 'guest', 'approved', null),
  ('55555555-aaaa-aaaa-aaaa-555555555555', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '55555555-5555-5555-5555-555555555555', null, 'member', 'approved', now());

insert into public.cycles (id, fund_id, number, due_date, status)
values ('cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 1, '2027-02-05', 'collecting');

insert into public.shares (id, fund_id, membership_id)
values
  ('dddddddd-1111-1111-1111-dddddddddddd', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-aaaa-aaaa-aaaa-111111111111'),
  ('dddddddd-3333-3333-3333-dddddddddddd', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '33333333-aaaa-aaaa-aaaa-333333333333'),
  ('dddddddd-4444-4444-4444-dddddddddddd', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '44444444-aaaa-aaaa-aaaa-444444444444'),
  ('dddddddd-5555-5555-5555-dddddddddddd', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '55555555-aaaa-aaaa-aaaa-555555555555');

insert into public.payments (id, fund_id, cycle_id, share_id, status)
values
  ('eeeeeeee-1111-1111-1111-eeeeeeeeeeee', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-1111-1111-1111-dddddddddddd', 'due'),
  ('eeeeeeee-3333-3333-3333-eeeeeeeeeeee', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-3333-3333-3333-dddddddddddd', 'due'),
  ('eeeeeeee-4444-4444-4444-eeeeeeeeeeee', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-4444-4444-4444-dddddddddddd', 'due'),
  ('eeeeeeee-5555-5555-5555-eeeeeeeeeeee', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-5555-5555-5555-dddddddddddd', 'due');

-- Fund B (draft fund with all 2 shares filled & rules accepted, for start_fund() tests)
insert into public.funds (id, name, status, instalment_paise, total_shares, due_day, created_by)
values ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'Audit Fund B', 'draft', 50000, 2, 10, '11111111-1111-1111-1111-111111111111');

insert into public.memberships (id, fund_id, user_id, guest_name, role, status, accepted_rules_at)
values
  ('11111111-bbbb-bbbb-bbbb-111111111111', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '11111111-1111-1111-1111-111111111111', null, 'host', 'approved', now()),
  ('33333333-bbbb-bbbb-bbbb-333333333333', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '33333333-3333-3333-3333-333333333333', null, 'member', 'approved', now());

insert into public.shares (id, fund_id, membership_id)
values
  ('dddddddd-bbbb-1111-1111-dddddddddddd', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '11111111-bbbb-bbbb-bbbb-111111111111'),
  ('dddddddd-bbbb-3333-3333-dddddddddddd', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '33333333-bbbb-bbbb-bbbb-333333333333');

-- ============================================================================
-- TEST 1: Direct fund activation blocked; legitimate start_fund() succeeds
-- ============================================================================
set local role authenticated;
set local request.jwt.claims = '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}';
do $$
declare
  rows_affected integer;
  v_status text;
  v_blocked boolean;
  v_err text;
begin
  -- 1a. Host cannot directly UPDATE funds to bypass start_fund()
  update public.funds set status = 'active' where id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
  get diagnostics rows_affected = row_count;
  select status into v_status from public.funds where id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
  if rows_affected <> 0 or v_status <> 'draft' then
    raise exception 'FAIL(1a): Host directly activated draft fund (rows=%, status=%)', rows_affected, v_status;
  end if;

  -- 1b. Host cannot directly INSERT into public.funds bypassing create_fund()
  v_blocked := false;
  begin
    insert into public.funds (name, status, instalment_paise, total_shares, due_day, created_by)
    values ('Bypass Fund', 'active', 10000, 2, 5, '11111111-1111-1111-1111-111111111111');
  exception when others then
    v_blocked := true;
    v_err := sqlerrm;
  end;
  if not v_blocked then
    raise exception 'FAIL(1b): Host directly inserted into public.funds bypassing create_fund()';
  end if;

  -- 1c. Member cannot call start_fund()
  perform set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated"}', true);
  v_blocked := false;
  begin
    perform public.start_fund('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');
  exception when others then
    v_blocked := true;
    v_err := sqlerrm;
  end;
  if not v_blocked or v_err not ilike '%Only host or co-host can start%' then
    raise exception 'FAIL(1c): Member start_fund() not properly rejected (blocked=%, err=%)', v_blocked, v_err;
  end if;

  -- 1d. Legitimate Host start_fund() succeeds and activates Fund B
  perform set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
  perform public.start_fund('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');
  select status into v_status from public.funds where id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
  if v_status <> 'active' then
    raise exception 'FAIL(1d): Legitimate start_fund() did not activate Fund B (status=%)', v_status;
  end if;
end $$;

-- ============================================================================
-- TEST 2: Co-host role escalation blocked; legitimate host role change succeeds
-- ============================================================================
set local role authenticated;
set local request.jwt.claims = '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}';
do $$
declare
  rows_affected integer;
  v_role text;
  v_blocked boolean;
  v_err text;
begin
  -- 2a. Co-host cannot self-promote via direct UPDATE
  update public.memberships set role = 'host' where id = '22222222-aaaa-aaaa-aaaa-222222222222';
  get diagnostics rows_affected = row_count;
  select role into v_role from public.memberships where id = '22222222-aaaa-aaaa-aaaa-222222222222';
  if rows_affected <> 0 or v_role <> 'co_host' then
    raise exception 'FAIL(2a): Co-host self-promoted via direct UPDATE (rows=%, role=%)', rows_affected, v_role;
  end if;

  -- 2b. Co-host cannot demote Host via direct UPDATE
  update public.memberships set role = 'member' where id = '11111111-aaaa-aaaa-aaaa-111111111111';
  get diagnostics rows_affected = row_count;
  select role into v_role from public.memberships where id = '11111111-aaaa-aaaa-aaaa-111111111111';
  if rows_affected <> 0 or v_role <> 'host' then
    raise exception 'FAIL(2b): Co-host demoted host via direct UPDATE (rows=%, role=%)', rows_affected, v_role;
  end if;

  -- 2c. Co-host cannot call transfer_host()
  v_blocked := false;
  begin
    perform public.transfer_host('22222222-aaaa-aaaa-aaaa-222222222222');
  exception when others then
    v_blocked := true;
    v_err := sqlerrm;
  end;
  if not v_blocked or v_err not ilike '%Only the host can transfer host%' then
    raise exception 'FAIL(2c): Co-host transfer_host() not properly rejected (blocked=%, err=%)', v_blocked, v_err;
  end if;

  -- 2d. Co-host cannot call set_co_host()
  v_blocked := false;
  begin
    perform public.set_co_host('33333333-aaaa-aaaa-aaaa-333333333333', true);
  exception when others then
    v_blocked := true;
    v_err := sqlerrm;
  end;
  if not v_blocked or v_err not ilike '%Only the host can name a co-host%' then
    raise exception 'FAIL(2d): Co-host set_co_host() not properly rejected (blocked=%, err=%)', v_blocked, v_err;
  end if;

  -- 2e. Legitimate Host set_co_host() succeeds
  perform set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
  perform public.set_co_host('55555555-aaaa-aaaa-aaaa-555555555555', true);
  select role into v_role from public.memberships where id = '55555555-aaaa-aaaa-aaaa-555555555555';
  if v_role <> 'co_host' then
    raise exception 'FAIL(2e): Legitimate host set_co_host(true) failed (role=%)', v_role;
  end if;
  -- Restore member2 role to 'member' for subsequent storage tests
  perform public.set_co_host('55555555-aaaa-aaaa-aaaa-555555555555', false);
end $$;

-- ============================================================================
-- TEST 3: Guest/other payment claiming & cross-fund proof injection blocked;
--         legitimate claim + proof + rejection replacement succeed
-- ============================================================================
set local role authenticated;
set local request.jwt.claims = '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated"}';
do $$
declare
  v_blocked boolean;
  v_err text;
  v_status text;
  v_proof text;
begin
  -- 3a. Member cannot claim Host's payment
  v_blocked := false;
  begin
    perform public.claim_payment('cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-1111-1111-1111-dddddddddddd', 'UTR1');
  exception when others then
    v_blocked := true;
    v_err := sqlerrm;
  end;
  if not v_blocked or v_err not ilike '%only claim your own share%' then
    raise exception 'FAIL(3a): Member claiming Host payment not rejected (blocked=%, err=%)', v_blocked, v_err;
  end if;

  -- 3b. Member cannot claim Guest (NULL user_id) payment
  v_blocked := false;
  begin
    perform public.claim_payment('cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-4444-4444-4444-dddddddddddd', 'UTR2');
  exception when others then
    v_blocked := true;
    v_err := sqlerrm;
  end;
  if not v_blocked or v_err not ilike '%only claim your own share%' then
    raise exception 'FAIL(3b): Member claiming Guest payment not rejected (blocked=%, err=%)', v_blocked, v_err;
  end if;

  -- 3c. Member cannot inject cross-fund proof_path
  v_blocked := false;
  begin
    perform public.claim_payment('cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-3333-3333-3333-dddddddddddd', 'UTR3', 'other-fund/evil.jpg');
  exception when others then
    v_blocked := true;
    v_err := sqlerrm;
  end;
  if not v_blocked or v_err not ilike '%Invalid payment proof path%' then
    raise exception 'FAIL(3c): Cross-fund proof_path not rejected (blocked=%, err=%)', v_blocked, v_err;
  end if;

  -- 3d. Member cannot inject non-image extension in proof_path
  v_blocked := false;
  begin
    perform public.claim_payment(
      'cccccccc-aaaa-aaaa-aaaa-cccccccccccc',
      'dddddddd-3333-3333-3333-dddddddddddd',
      'UTR4',
      'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/cccccccc-aaaa-aaaa-aaaa-cccccccccccc-dddddddd-3333-3333-3333-dddddddddddd-1700000000000.pdf'
    );
  exception when others then
    v_blocked := true;
    v_err := sqlerrm;
  end;
  if not v_blocked or v_err not ilike '%Invalid payment proof path%' then
    raise exception 'FAIL(3d): Non-image proof_path not rejected (blocked=%, err=%)', v_blocked, v_err;
  end if;

  -- 3e. Legitimate Member claim_payment with valid timestamped proof_path succeeds
  perform public.claim_payment(
    'cccccccc-aaaa-aaaa-aaaa-cccccccccccc',
    'dddddddd-3333-3333-3333-dddddddddddd',
    'UTR-OK-1',
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/cccccccc-aaaa-aaaa-aaaa-cccccccccccc-dddddddd-3333-3333-3333-dddddddddddd-1700000000001.jpg'
  );
  select status, proof_path into v_status, v_proof
  from public.payments
  where id = 'eeeeeeee-3333-3333-3333-eeeeeeeeeeee';
  if v_status <> 'claimed' or v_proof not like '%-1700000000001.jpg' then
    raise exception 'FAIL(3e): Legitimate claim_payment failed (status=%, proof=%)', v_status, v_proof;
  end if;

  -- 3f. Replacement flow: Host rejects payment, Member re-claims with new timestamped proof_path
  perform set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
  perform public.reject_payment('eeeeeeee-3333-3333-3333-eeeeeeeeeeee', 'Blurry screenshot');
  perform set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated"}', true);
  perform public.claim_payment(
    'cccccccc-aaaa-aaaa-aaaa-cccccccccccc',
    'dddddddd-3333-3333-3333-dddddddddddd',
    'UTR-OK-2',
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/cccccccc-aaaa-aaaa-aaaa-cccccccccccc-dddddddd-3333-3333-3333-dddddddddddd-1700000000002.png'
  );
  select status, proof_path into v_status, v_proof
  from public.payments
  where id = 'eeeeeeee-3333-3333-3333-eeeeeeeeeeee';
  if v_status <> 'claimed' or v_proof not like '%-1700000000002.png' then
    raise exception 'FAIL(3f): Replacement claim_payment failed (status=%, proof=%)', v_status, v_proof;
  end if;

  -- 3g. Legitimate Host claim_payment on Guest share succeeds
  perform set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
  perform public.claim_payment('cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-4444-4444-4444-dddddddddddd', 'GUEST-CASH');
  select status into v_status from public.payments where id = 'eeeeeeee-4444-4444-4444-eeeeeeeeeeee';
  if v_status <> 'claimed' then
    raise exception 'FAIL(3g): Host claiming Guest share failed (status=%)', v_status;
  end if;
end $$;

-- ============================================================================
-- TEST 4: Payment-proof storage policies (upload ownership, read scoping, immutability)
-- ============================================================================
set local role authenticated;
do $$
declare
  v_blocked boolean;
  v_count integer;
  v_rows integer;
  v_member_obj text := 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/cccccccc-aaaa-aaaa-aaaa-cccccccccccc-dddddddd-3333-3333-3333-dddddddddddd-1700000000002.png';
  v_other_share_obj text := 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/cccccccc-aaaa-aaaa-aaaa-cccccccccccc-dddddddd-5555-5555-5555-dddddddddddd-1700000000003.png';
  v_cross_fund_obj text := 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/cccccccc-aaaa-aaaa-aaaa-cccccccccccc-dddddddd-3333-3333-3333-dddddddddddd-1700000000004.png';
begin
  -- 4a. Member cannot upload proof for another member's share
  perform set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated"}', true);
  v_blocked := false;
  begin
    insert into storage.objects (bucket_id, name, owner)
    values ('payment-proofs', v_other_share_obj, '33333333-3333-3333-3333-333333333333');
  exception when others then
    v_blocked := true;
  end;
  if not v_blocked then
    raise exception 'FAIL(4a): Member uploaded proof for another member share';
  end if;

  -- 4b. Member cannot upload proof into a fund/share they don't own
  v_blocked := false;
  begin
    insert into storage.objects (bucket_id, name, owner)
    values ('payment-proofs', v_cross_fund_obj, '33333333-3333-3333-3333-333333333333');
  exception when others then
    v_blocked := true;
  end;
  if not v_blocked then
    raise exception 'FAIL(4b): Member uploaded proof with mismatched fund/share';
  end if;

  -- 4c. Legitimate Member upload for own share succeeds
  insert into storage.objects (bucket_id, name, owner)
  values ('payment-proofs', v_member_obj, '33333333-3333-3333-3333-333333333333');

  -- 4d. Uploader (owner) can SELECT own proof
  select count(*) into v_count from storage.objects where bucket_id = 'payment-proofs' and name = v_member_obj;
  if v_count <> 1 then
    raise exception 'FAIL(4d): Uploader could not SELECT own proof (count=%)', v_count;
  end if;

  -- 4e. Member cannot UPDATE or DELETE uploaded proof (immutable)
  update storage.objects set name = v_member_obj || '.hack' where bucket_id = 'payment-proofs' and name = v_member_obj;
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'FAIL(4e-upd): Member updated storage object';
  end if;
  v_blocked := false;
  v_rows := 0;
  begin
    delete from storage.objects where bucket_id = 'payment-proofs' and name = v_member_obj;
    get diagnostics v_rows = row_count;
  exception when insufficient_privilege then
    v_blocked := true;
  end;
  if not v_blocked and v_rows <> 0 then
    raise exception 'FAIL(4e-del): Member deleted storage object (rows=%)', v_rows;
  end if;

  -- 4f. Another member in the same fund CANNOT SELECT Member's proof
  perform set_config('request.jwt.claims', '{"sub":"55555555-5555-5555-5555-555555555555","role":"authenticated"}', true);
  select count(*) into v_count from storage.objects where bucket_id = 'payment-proofs' and name = v_member_obj;
  if v_count <> 0 then
    raise exception 'FAIL(4f): Other member could SELECT someone else proof (count=%)', v_count;
  end if;

  -- 4g. Host CAN SELECT Member's proof
  perform set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
  select count(*) into v_count from storage.objects where bucket_id = 'payment-proofs' and name = v_member_obj;
  if v_count <> 1 then
    raise exception 'FAIL(4g): Host could not SELECT member proof (count=%)', v_count;
  end if;
end $$;

-- ============================================================================
-- TEST 5: Reminder execution permissions (authenticated/anon blocked; service_role allowed)
-- ============================================================================
do $$
declare
  v_blocked boolean;
  v_sqlstate text;
begin
  -- 5a. Privilege metadata check
  if has_function_privilege('authenticated', 'public.run_daily_reminders(timestamptz)', 'EXECUTE') then
    raise exception 'FAIL(5a): authenticated still has EXECUTE on run_daily_reminders';
  end if;
  if has_function_privilege('anon', 'public.run_daily_reminders(timestamptz)', 'EXECUTE') then
    raise exception 'FAIL(5a): anon still has EXECUTE on run_daily_reminders';
  end if;
  if not has_function_privilege('service_role', 'public.run_daily_reminders(timestamptz)', 'EXECUTE') then
    raise exception 'FAIL(5a): service_role lacks EXECUTE on run_daily_reminders';
  end if;

  -- 5b. Runtime call as authenticated fails with 42501 insufficient_privilege
  set local role authenticated;
  v_blocked := false;
  begin
    perform public.run_daily_reminders();
  exception when insufficient_privilege then
    v_blocked := true;
    v_sqlstate := sqlstate;
  end;
  if not v_blocked or v_sqlstate <> '42501' then
    raise exception 'FAIL(5b): authenticated call to run_daily_reminders not blocked (blocked=%, sqlstate=%)', v_blocked, v_sqlstate;
  end if;

  -- 5c. Runtime call as anon fails with 42501 insufficient_privilege
  set local role anon;
  v_blocked := false;
  begin
    perform public.run_daily_reminders();
  exception when insufficient_privilege then
    v_blocked := true;
    v_sqlstate := sqlstate;
  end;
  if not v_blocked or v_sqlstate <> '42501' then
    raise exception 'FAIL(5c): anon call to run_daily_reminders not blocked (blocked=%, sqlstate=%)', v_blocked, v_sqlstate;
  end if;

  -- 5d. Runtime call as service_role succeeds
  set local role service_role;
  perform public.run_daily_reminders();
end $$;

rollback;

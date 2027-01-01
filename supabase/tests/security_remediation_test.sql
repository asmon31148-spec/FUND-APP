-- Orbit Security Remediation Adversarial SQL Tests
-- Run in Supabase SQL Editor or psql. Everything runs inside a transaction and rolls back.

begin;

insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'host@orbit.test', '{"display_name":"Host"}'),
  ('22222222-2222-2222-2222-222222222222', 'cohost@orbit.test', '{"display_name":"CoHost"}'),
  ('33333333-3333-3333-3333-333333333333', 'member@orbit.test', '{"display_name":"Member"}')
on conflict (id) do nothing;

insert into public.funds (id, name, status, instalment_paise, total_shares, due_day, created_by)
values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Audit Fund', 'draft', 50000, 3, 5, '11111111-1111-1111-1111-111111111111');

insert into public.memberships (id, fund_id, user_id, guest_name, role, status, accepted_rules_at)
values
  ('11111111-aaaa-aaaa-aaaa-111111111111', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-1111-1111-1111-111111111111', null, 'host', 'approved', now()),
  ('22222222-aaaa-aaaa-aaaa-222222222222', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '22222222-2222-2222-2222-222222222222', null, 'co_host', 'approved', now()),
  ('33333333-aaaa-aaaa-aaaa-333333333333', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '33333333-3333-3333-3333-333333333333', null, 'member', 'approved', now()),
  ('44444444-aaaa-aaaa-aaaa-444444444444', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', null, 'Guest', 'guest', 'approved', null);

insert into public.cycles (id, fund_id, number, due_date, status)
values ('cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 1, '2027-02-05', 'collecting');

insert into public.shares (id, fund_id, membership_id)
values
  ('dddddddd-1111-1111-1111-dddddddddddd', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-aaaa-aaaa-aaaa-111111111111'),
  ('dddddddd-3333-3333-3333-dddddddddddd', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '33333333-aaaa-aaaa-aaaa-333333333333'),
  ('dddddddd-4444-4444-4444-dddddddddddd', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '44444444-aaaa-aaaa-aaaa-444444444444');

insert into public.payments (fund_id, cycle_id, share_id, status)
values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-1111-1111-1111-dddddddddddd', 'due'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-3333-3333-3333-dddddddddddd', 'due'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-4444-4444-4444-dddddddddddd', 'due');

-- Test 1: Host cannot directly UPDATE funds to bypass start_fund()
set local role authenticated;
set local request.jwt.claims = '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}';
do $$
declare
  rows_affected integer;
begin
  update public.funds set status = 'active' where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  get diagnostics rows_affected = row_count;
  if rows_affected <> 0 then
    raise exception 'FAIL: Host directly activated draft fund bypassing start_fund()';
  end if;
end $$;

-- Test 2: Co-host cannot directly escalate role to host or demote original host
set local request.jwt.claims = '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}';
do $$
declare
  rows_affected integer;
begin
  update public.memberships set role = 'host' where id = '22222222-aaaa-aaaa-aaaa-222222222222';
  get diagnostics rows_affected = row_count;
  if rows_affected <> 0 then
    raise exception 'FAIL: Co-host self-promoted to host via direct UPDATE';
  end if;

  begin
    perform public.transfer_host('22222222-aaaa-aaaa-aaaa-222222222222');
    raise exception 'FAIL: Co-host called transfer_host()';
  exception when raise_exception then
    null; -- expected
  end;
end $$;

-- Test 3: Normal member cannot claim Host's payment OR Guest's NULL-user_id payment,
-- and cannot inject cross-fund proof_path.
set local request.jwt.claims = '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated"}';
do $$
begin
  begin
    perform public.claim_payment('cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-1111-1111-1111-dddddddddddd', 'UTR1');
    raise exception 'FAIL: Member claimed Host payment';
  exception when raise_exception then null; end;

  begin
    perform public.claim_payment('cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-4444-4444-4444-dddddddddddd', 'UTR2');
    raise exception 'FAIL: Member claimed Guest (NULL user_id) payment';
  exception when raise_exception then null; end;

  begin
    perform public.claim_payment('cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-3333-3333-3333-dddddddddddd', 'UTR3', 'other-fund/evil.jpg');
    raise exception 'FAIL: Member injected cross-fund proof_path';
  exception when raise_exception then null; end;

  -- Test 4: authenticated cannot call run_daily_reminders()
  begin
    perform public.run_daily_reminders();
    raise exception 'FAIL: authenticated user called run_daily_reminders()';
  exception when insufficient_privilege then null; end;
end $$;

rollback;

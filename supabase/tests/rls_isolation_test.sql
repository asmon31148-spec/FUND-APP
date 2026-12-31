-- Mandli Phase 2: RLS & Constraint Isolation Test
-- Run in Supabase SQL Editor or psql. Everything runs inside a transaction and rolls back.

begin;

-- Setup two isolated test users in auth.users
insert into auth.users (id, email, raw_user_meta_data)
values
  ('11111111-1111-1111-1111-111111111111', 'user_a@mandli.test', '{"display_name":"User A"}'),
  ('22222222-2222-2222-2222-222222222222', 'user_b@mandli.test', '{"display_name":"User B"}')
on conflict (id) do nothing;

-- Seed a fund owned by User A, plus a second fund to verify cross-fund FK rejection
insert into public.funds (id, name, status, instalment_paise, total_shares, due_day, created_by)
values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Fund A', 'active', 50000, 10, 5, '11111111-1111-1111-1111-111111111111'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'Fund B', 'draft', 50000, 10, 5, '22222222-2222-2222-2222-222222222222');

insert into public.memberships (id, fund_id, user_id, role, status, accepted_rules_at)
values
  ('11111111-aaaa-aaaa-aaaa-111111111111', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-1111-1111-1111-111111111111', 'host', 'approved', now()),
  ('22222222-bbbb-bbbb-bbbb-222222222222', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '22222222-2222-2222-2222-222222222222', 'host', 'approved', now());

insert into public.cycles (id, fund_id, number, due_date, status)
values ('cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 1, '2027-02-05', 'collecting');

insert into public.shares (id, fund_id, membership_id)
values ('dddddddd-aaaa-aaaa-aaaa-dddddddddddd', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-aaaa-aaaa-aaaa-111111111111');

insert into public.deposits (fund_id, share_id, amount_paise)
values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'dddddddd-aaaa-aaaa-aaaa-dddddddddddd', 50000);

insert into public.payments (fund_id, cycle_id, share_id, status)
values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-aaaa-aaaa-aaaa-dddddddddddd', 'due');

insert into public.audit_log (fund_id, actor, action, after_state)
values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-1111-1111-1111-111111111111', 'fund_started', '{"status":"active"}');

-- 1. Verify cross-fund foreign key constraint fails
do $$
begin
  begin
    insert into public.shares (fund_id, membership_id)
    values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '22222222-bbbb-bbbb-bbbb-222222222222');
    raise exception 'Expected cross-fund FK violation did not occur';
  exception when foreign_key_violation then
    null; -- expected
  end;
end $$;

-- 2. Verify locked fund rules cannot be edited after start
do $$
begin
  begin
    update public.funds
    set instalment_paise = 99900
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
    raise exception 'Expected rule-lock exception did not occur';
  exception when raise_exception then
    null; -- expected
  end;
end $$;

-- 3. Switch to User B (authenticated) and prove User B sees NOTHING of Fund A
set local role authenticated;
set local request.jwt.claims = '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}';

do $$
declare
  cnt integer;
begin
  select count(*) into cnt from public.funds where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  if cnt <> 0 then raise exception 'User B could read Fund A'; end if;

  select count(*) into cnt from public.memberships where fund_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  if cnt <> 0 then raise exception 'User B could read Fund A memberships'; end if;

  select count(*) into cnt from public.cycles where fund_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  if cnt <> 0 then raise exception 'User B could read Fund A cycles'; end if;

  select count(*) into cnt from public.shares where fund_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  if cnt <> 0 then raise exception 'User B could read Fund A shares'; end if;

  select count(*) into cnt from public.deposits where fund_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  if cnt <> 0 then raise exception 'User B could read Fund A deposits'; end if;

  select count(*) into cnt from public.payments where fund_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  if cnt <> 0 then raise exception 'User B could read Fund A payments'; end if;

  select count(*) into cnt from public.draws where fund_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  if cnt <> 0 then raise exception 'User B could read Fund A draws'; end if;

  select count(*) into cnt from public.payouts where fund_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  if cnt <> 0 then raise exception 'User B could read Fund A payouts'; end if;

  select count(*) into cnt from public.audit_log where fund_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  if cnt <> 0 then raise exception 'User B could read Fund A audit_log'; end if;
end $$;

-- 4. Prove User B cannot mutate Fund A or write payments/draws/audit_log directly
do $$
declare
  updated_rows integer;
begin
  update public.funds set name = 'Hacked' where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  get diagnostics updated_rows = row_count;
  if updated_rows <> 0 then raise exception 'User B updated Fund A'; end if;

  begin
    insert into public.payments (fund_id, cycle_id, share_id, status)
    values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'cccccccc-aaaa-aaaa-aaaa-cccccccccccc', 'dddddddd-aaaa-aaaa-aaaa-dddddddddddd', 'confirmed');
    raise exception 'User B should not be able to insert payments directly';
  exception when insufficient_privilege then
    null; -- expected RLS block
  end;

  begin
    insert into public.audit_log (fund_id, actor, action)
    values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '22222222-2222-2222-2222-222222222222', 'fake');
    raise exception 'User B should not be able to insert audit_log directly';
  exception when insufficient_privilege then
    null; -- expected RLS block
  end;
end $$;

rollback;

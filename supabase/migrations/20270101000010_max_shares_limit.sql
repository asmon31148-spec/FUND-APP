-- Orbit: Allow host to set max_shares_per_member when creating a fund

create or replace function public.create_fund(
  p_name text,
  p_instalment_paise integer,
  p_total_shares integer,
  p_due_day integer,
  p_invite_hash text,
  p_host_shares integer default 1,
  p_max_shares_per_member integer default 2
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_fund_id uuid;
  v_membership_id uuid;
  i integer;
begin
  if v_uid is null then
    raise exception 'Authentication required.';
  end if;
  if length(trim(coalesce(p_name, ''))) = 0 then
    raise exception 'Fund name is required.';
  end if;
  if p_instalment_paise <= 0 then
    raise exception 'Instalment must be greater than zero.';
  end if;
  if p_total_shares < 2 then
    raise exception 'A fund needs at least 2 shares.';
  end if;
  if p_due_day < 1 or p_due_day > 28 then
    raise exception 'Monthly payment day must be between 1 and 28.';
  end if;
  if p_max_shares_per_member < 1 or p_max_shares_per_member > p_total_shares then
    raise exception 'Max shares per person must be between 1 and total shares.';
  end if;
  if p_host_shares < 1 or p_host_shares > p_max_shares_per_member then
    raise exception 'Host shares must be between 1 and %.', p_max_shares_per_member;
  end if;

  insert into public.funds (
    name, status, instalment_paise, total_shares, due_day, max_shares_per_member, invite_hash, created_by
  )
  values (
    trim(p_name), 'draft', p_instalment_paise, p_total_shares, p_due_day, p_max_shares_per_member, p_invite_hash, v_uid
  )
  returning id into v_fund_id;

  insert into public.memberships (
    fund_id, user_id, role, status, requested_shares, accepted_rules_at
  )
  values (
    v_fund_id, v_uid, 'host', 'approved', p_host_shares, now()
  )
  returning id into v_membership_id;

  for i in 1..p_host_shares loop
    insert into public.shares (fund_id, membership_id)
    values (v_fund_id, v_membership_id);
  end loop;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    v_fund_id,
    v_uid,
    'fund_created',
    jsonb_build_object(
      'name', trim(p_name),
      'instalment_paise', p_instalment_paise,
      'total_shares', p_total_shares,
      'due_day', p_due_day,
      'max_shares_per_member', p_max_shares_per_member
    )
  );

  return v_fund_id;
end;
$$;

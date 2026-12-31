-- Orbit: Edit and Delete Draft Funds (only before Start; rules lock after Start)

create or replace function public.update_draft_fund(
  p_fund_id uuid,
  p_name text,
  p_instalment_paise integer,
  p_total_shares integer,
  p_due_day integer
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_fund public.funds%rowtype;
  v_used_shares integer;
begin
  if not public.is_fund_host(p_fund_id) then
    raise exception 'Only host or co-host can edit this fund.';
  end if;

  select * into v_fund from public.funds where id = p_fund_id for update;
  if not found then
    raise exception 'Fund not found.';
  end if;
  if v_fund.status <> 'draft' then
    raise exception 'Rules are locked once the fund has started.';
  end if;

  select count(*) into v_used_shares from public.shares where fund_id = p_fund_id;
  if p_total_shares < greatest(2, v_used_shares) then
    raise exception 'Total shares cannot be less than already allocated shares (%).', v_used_shares;
  end if;
  if p_instalment_paise <= 0 then
    raise exception 'Instalment must be greater than zero.';
  end if;
  if p_due_day < 1 or p_due_day > 28 then
    raise exception 'Due day must be between 1 and 28.';
  end if;

  update public.funds
  set name = trim(p_name),
      instalment_paise = p_instalment_paise,
      total_shares = p_total_shares,
      due_day = p_due_day
  where id = p_fund_id;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    p_fund_id,
    auth.uid(),
    'fund_edited',
    jsonb_build_object(
      'name', trim(p_name),
      'instalment_paise', p_instalment_paise,
      'total_shares', p_total_shares,
      'due_day', p_due_day
    )
  );
end;
$$;

create or replace function public.delete_draft_fund(
  p_fund_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_fund public.funds%rowtype;
begin
  if not public.is_fund_host(p_fund_id) then
    raise exception 'Only host or co-host can delete this fund.';
  end if;

  select * into v_fund from public.funds where id = p_fund_id for update;
  if not found then
    return;
  end if;
  if v_fund.status <> 'draft' then
    raise exception 'Cannot delete a fund after it has started.';
  end if;

  delete from public.funds where id = p_fund_id;
end;
$$;

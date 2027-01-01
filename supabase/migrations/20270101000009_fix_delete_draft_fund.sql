-- Orbit: Fix delete_draft_fund without violating append-only audit_log
-- Uses status = 'deleted' so audit_log remains immutable and untouched.

alter table public.funds
  drop constraint if exists funds_status_check;

alter table public.funds
  add constraint funds_status_check
  check (status in ('draft', 'active', 'completed', 'deleted'));

drop policy if exists "funds_select_member" on public.funds;
create policy "funds_select_member"
on public.funds for select to authenticated
using (
  status <> 'deleted'
  and (public.is_fund_member(id) or created_by = auth.uid())
);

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
  if not found or v_fund.status = 'deleted' then
    return;
  end if;
  if v_fund.status <> 'draft' then
    raise exception 'Cannot delete a fund after it has started.';
  end if;

  update public.funds
  set status = 'deleted',
      invite_hash = null
  where id = p_fund_id;

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    p_fund_id,
    auth.uid(),
    'fund_deleted',
    jsonb_build_object('name', v_fund.name)
  );
end;
$$;

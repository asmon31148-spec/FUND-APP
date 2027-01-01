-- Orbit Active Fund Edit with Conditional Co-Host Approval (v17):
-- Host can edit an active fund.
--   - If an approved co-host exists: creates a pending request that a co-host must approve/reject.
--   - If NO approved co-host exists: applies immediately.

-- 1. Allow approved active-fund edits only when our SECURITY DEFINER RPC sets the local GUC
create or replace function public.enforce_fund_rules_lock()
returns trigger
language plpgsql
as $$
begin
  if old.status <> 'draft' then
    if current_setting('orbit.allow_active_fund_edit', true) = 'true' then
      -- total_shares remains locked even during active fund edits
      if new.total_shares <> old.total_shares then
        raise exception 'Share count cannot be changed after a fund starts.';
      end if;
      return new;
    end if;

    if new.instalment_paise <> old.instalment_paise
       or new.total_shares <> old.total_shares
       or new.due_day <> old.due_day then
      raise exception 'Fund rules (amount, share count, due day) are locked after start.';
    end if;
  end if;
  return new;
end;
$$;

-- 2. Fund edit requests table
create table if not exists public.fund_edit_requests (
  id uuid primary key default gen_random_uuid(),
  fund_id uuid not null references public.funds(id) on delete cascade,
  requested_by uuid not null references public.profiles(id),
  proposed_name text not null check (length(trim(proposed_name)) > 0),
  proposed_instalment_paise integer not null check (proposed_instalment_paise > 0),
  proposed_due_day integer not null check (proposed_due_day between 1 and 28),
  proposed_total_duration_days integer not null check (proposed_total_duration_days >= 2),
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected', 'applied')),
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists idx_fund_edit_requests_fund_status
  on public.fund_edit_requests (fund_id, status, created_at desc);

alter table public.fund_edit_requests enable row level security;

drop policy if exists "fund_edit_requests_select_member" on public.fund_edit_requests;
create policy "fund_edit_requests_select_member"
on public.fund_edit_requests for select to authenticated
using (public.is_fund_member(fund_id));

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'fund_edit_requests'
  ) then
    alter publication supabase_realtime add table public.fund_edit_requests;
  end if;
end $$;

-- 3. Host requests an active fund edit (immediate if no co-host, pending if co-host exists)
create or replace function public.request_active_fund_edit(
  p_fund_id uuid,
  p_name text,
  p_instalment_paise integer,
  p_due_day integer,
  p_total_duration_days integer
)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_fund public.funds%rowtype;
  v_caller_role text;
  v_has_cohost boolean;
  v_clean_name text := trim(coalesce(p_name, ''));
begin
  if v_uid is null then
    raise exception 'Authentication required.';
  end if;

  select * into v_fund from public.funds where id = p_fund_id for update;
  if not found then
    raise exception 'Fund not found.';
  end if;
  if v_fund.status <> 'active' then
    raise exception 'Only active funds can use active fund edit.';
  end if;

  select m.role into v_caller_role
  from public.memberships m
  where m.fund_id = p_fund_id
    and m.user_id = v_uid
    and m.status = 'approved';

  if v_caller_role <> 'host' then
    raise exception 'Only the fund host can edit an active fund.';
  end if;

  if length(v_clean_name) = 0 then
    raise exception 'Fund name is required.';
  end if;
  if p_instalment_paise is null or p_instalment_paise <= 0 then
    raise exception 'Monthly deposit must be positive.';
  end if;
  if p_due_day is null or p_due_day < 1 or p_due_day > 28 then
    raise exception 'Due day must be between 1 and 28.';
  end if;
  if p_total_duration_days is null or p_total_duration_days < v_fund.total_shares then
    raise exception 'Duration must be at least % days.', v_fund.total_shares;
  end if;

  select exists (
    select 1
    from public.memberships m
    where m.fund_id = p_fund_id
      and m.role = 'co_host'
      and m.status = 'approved'
      and m.user_id is not null
  ) into v_has_cohost;

  if not v_has_cohost then
    perform set_config('orbit.allow_active_fund_edit', 'true', true);

    update public.funds
    set name = v_clean_name,
        instalment_paise = p_instalment_paise,
        due_day = p_due_day,
        total_duration_days = p_total_duration_days
    where id = p_fund_id;

    insert into public.fund_edit_requests (
      fund_id, requested_by, proposed_name, proposed_instalment_paise,
      proposed_due_day, proposed_total_duration_days, status, reviewed_by, reviewed_at
    ) values (
      p_fund_id, v_uid, v_clean_name, p_instalment_paise,
      p_due_day, p_total_duration_days, 'applied', v_uid, now()
    );

    insert into public.audit_log (fund_id, actor, action, before_state, after_state)
    values (
      p_fund_id,
      v_uid,
      'active_fund_edited',
      jsonb_build_object(
        'name', v_fund.name,
        'instalment_paise', v_fund.instalment_paise,
        'due_day', v_fund.due_day,
        'total_duration_days', v_fund.total_duration_days
      ),
      jsonb_build_object(
        'name', v_clean_name,
        'instalment_paise', p_instalment_paise,
        'due_day', p_due_day,
        'total_duration_days', p_total_duration_days
      )
    );

    return 'applied';
  end if;

  -- Supersede any previous pending edit request for this fund
  update public.fund_edit_requests
  set status = 'rejected',
      reviewed_by = v_uid,
      reviewed_at = now()
  where fund_id = p_fund_id and status = 'pending';

  insert into public.fund_edit_requests (
    fund_id, requested_by, proposed_name, proposed_instalment_paise,
    proposed_due_day, proposed_total_duration_days, status
  ) values (
    p_fund_id, v_uid, v_clean_name, p_instalment_paise,
    p_due_day, p_total_duration_days, 'pending'
  );

  insert into public.audit_log (fund_id, actor, action, after_state)
  values (
    p_fund_id,
    v_uid,
    'active_fund_edit_requested',
    jsonb_build_object(
      'name', v_clean_name,
      'instalment_paise', p_instalment_paise,
      'due_day', p_due_day,
      'total_duration_days', p_total_duration_days
    )
  );

  return 'pending_co_host';
end;
$$;

-- 4. Co-host approves or rejects a pending active fund edit request
create or replace function public.respond_fund_edit_request(
  p_request_id uuid,
  p_approve boolean
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_req public.fund_edit_requests%rowtype;
  v_fund public.funds%rowtype;
  v_caller_role text;
begin
  if v_uid is null then
    raise exception 'Authentication required.';
  end if;

  select * into v_req from public.fund_edit_requests where id = p_request_id for update;
  if not found then
    raise exception 'Edit request not found.';
  end if;
  if v_req.status <> 'pending' then
    raise exception 'This edit request has already been handled.';
  end if;

  select m.role into v_caller_role
  from public.memberships m
  where m.fund_id = v_req.fund_id
    and m.user_id = v_uid
    and m.status = 'approved';

  if v_caller_role <> 'co_host' or v_uid = v_req.requested_by then
    raise exception 'Only an approved co-host can approve or reject this edit.';
  end if;

  if p_approve then
    select * into v_fund from public.funds where id = v_req.fund_id for update;
    perform set_config('orbit.allow_active_fund_edit', 'true', true);

    update public.funds
    set name = v_req.proposed_name,
        instalment_paise = v_req.proposed_instalment_paise,
        due_day = v_req.proposed_due_day,
        total_duration_days = v_req.proposed_total_duration_days
    where id = v_req.fund_id;

    update public.fund_edit_requests
    set status = 'approved',
        reviewed_by = v_uid,
        reviewed_at = now()
    where id = p_request_id;

    insert into public.audit_log (fund_id, actor, action, before_state, after_state)
    values (
      v_req.fund_id,
      v_uid,
      'active_fund_edit_approved',
      jsonb_build_object(
        'name', v_fund.name,
        'instalment_paise', v_fund.instalment_paise,
        'due_day', v_fund.due_day,
        'total_duration_days', v_fund.total_duration_days
      ),
      jsonb_build_object(
        'name', v_req.proposed_name,
        'instalment_paise', v_req.proposed_instalment_paise,
        'due_day', v_req.proposed_due_day,
        'total_duration_days', v_req.proposed_total_duration_days
      )
    );
  else
    update public.fund_edit_requests
    set status = 'rejected',
        reviewed_by = v_uid,
        reviewed_at = now()
    where id = p_request_id;

    insert into public.audit_log (fund_id, actor, action, after_state)
    values (
      v_req.fund_id,
      v_uid,
      'active_fund_edit_rejected',
      jsonb_build_object('request_id', p_request_id)
    );
  end if;
end;
$$;

-- Tenant-wide owners can create or move a branch into any company in their tenant.
-- Company-scoped owners/managers remain restricted to their assigned company.
-- This fixes the trigger-level denial without weakening the existing RLS policy.
begin;

create or replace function private.assign_creator_and_validate_branch_company()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_company uuid;
  v_company_count integer;
  v_is_super boolean;
begin
  v_is_super := exists (select 1 from public.super_owners so where so.user_id = v_uid);

  if tg_table_name in ('customers','suppliers','products') then
    if tg_op = 'INSERT' then
      if new.created_by is null then new.created_by := v_uid; end if;
      if not v_is_super and new.created_by is distinct from v_uid then
        raise exception 'Creator must be the authenticated user' using errcode='42501';
      end if;
    elsif new.created_by is distinct from old.created_by and not v_is_super then
      raise exception 'Record creator is immutable' using errcode='42501';
    end if;
    return new;
  end if;

  if tg_table_name = 'branches' then
    if new.company_id is null then
      select count(distinct ur.company_id), min(ur.company_id::text)::uuid
        into v_company_count, v_company
      from public.user_roles ur
      where ur.user_id = v_uid and ur.tenant_id = new.tenant_id and ur.company_id is not null;
      if v_company_count = 1 then
        new.company_id := v_company;
      else
        select count(*), min(c.id::text)::uuid
          into v_company_count, v_company
        from public.companies c where c.tenant_id = new.tenant_id;
        if v_company_count = 1 then new.company_id := v_company; end if;
      end if;
    end if;

    if new.company_id is null and exists (
      select 1 from public.companies c where c.tenant_id = new.tenant_id
    ) then
      raise exception 'Select the company that owns this branch' using errcode='23502';
    end if;

    if new.company_id is not null and not exists (
      select 1 from public.companies c
      where c.id = new.company_id and c.tenant_id = new.tenant_id
    ) then
      raise exception 'Branch company must belong to the same tenant' using errcode='23514';
    end if;

    -- Tenant owners have an explicit tenant-wide membership (owner + NULL
    -- company_id). Company managers must still match the selected company.
    if not v_is_super
      and not private.is_tenant_owner_user(v_uid, new.tenant_id)
      and new.company_id is not null
      and not exists (
        select 1 from public.user_roles ur
        where ur.user_id = v_uid and ur.tenant_id = new.tenant_id
          and ur.company_id = new.company_id and ur.role in ('owner','manager')
      )
    then
      raise exception 'You cannot create or move a branch outside your company' using errcode='42501';
    end if;
  end if;
  return new;
end;
$$;


-- RLS is a separate gate from the validation trigger. Tenant-wide owners
-- (owner role with company_id NULL) may manage branches in any company
-- belonging to their own tenant; company-scoped managers remain restricted.
drop policy if exists company_scope_branches_insert on public.branches;
create policy company_scope_branches_insert on public.branches
as restrictive for insert to authenticated
with check (
  exists (select 1 from public.super_owners so where so.user_id = (select auth.uid()))
  or private.is_tenant_owner_user((select auth.uid()), tenant_id)
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id = (select auth.uid())
      and ur.tenant_id = branches.tenant_id
      and ur.company_id = branches.company_id
      and ur.role in ('owner','manager')
  )
);

drop policy if exists company_scope_branches_update on public.branches;
create policy company_scope_branches_update on public.branches
as restrictive for update to authenticated
using (private.can_access_branch((select auth.uid()), tenant_id, id))
with check (
  exists (select 1 from public.super_owners so where so.user_id = (select auth.uid()))
  or private.is_tenant_owner_user((select auth.uid()), tenant_id)
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id = (select auth.uid())
      and ur.tenant_id = branches.tenant_id
      and ur.company_id = branches.company_id
      and ur.role in ('owner','manager')
  )
);

commit;

-- Tenant-wide owners can create or move a branch into any company in their tenant.
-- Company-scoped owners/managers remain restricted to their assigned company.
-- This fixes the trigger-level denial without weakening the existing RLS policy.
begin;

-- A tenant owner is a tenant-wide owner, not an owner role scoped to one branch.
CREATE OR REPLACE FUNCTION private.is_tenant_owner_user(
  _user_id uuid,
  _tenant_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT _user_id = (SELECT auth.uid())
    AND EXISTS (
      SELECT 1
      FROM public.user_roles ur
      WHERE ur.user_id = _user_id
        AND ur.tenant_id = _tenant_id
        AND ur.role = 'owner'
        AND ur.company_id IS NULL
        AND ur.branch_id IS NULL
    );
$function$;

-- A branch-scoped owner may access only the assigned branch, not every branch
-- or branchless company record in the tenant.
CREATE OR REPLACE FUNCTION private.can_access_branch(
  _user_id uuid,
  _tenant_id uuid,
  _branch_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT _user_id = (SELECT auth.uid())
    AND (
      EXISTS (SELECT 1 FROM public.super_owners so WHERE so.user_id = _user_id)
      OR EXISTS (
        SELECT 1 FROM public.user_roles tenant_owner
        WHERE tenant_owner.user_id = _user_id
          AND tenant_owner.tenant_id = _tenant_id
          AND tenant_owner.role = 'owner'
          AND tenant_owner.company_id IS NULL
          AND tenant_owner.branch_id IS NULL
      )
      OR EXISTS (
        SELECT 1
        FROM public.user_roles ur
        JOIN public.branches b ON b.id = _branch_id AND b.tenant_id = _tenant_id
        WHERE ur.user_id = _user_id
          AND ur.tenant_id = _tenant_id
          AND (
            (ur.role IN ('owner','manager','accountant')
             AND ur.branch_id IS NULL
             AND (
               (ur.company_id IS NOT NULL AND b.company_id = ur.company_id)
               OR (ur.company_id IS NULL AND b.company_id IS NULL)
             ))
            OR (ur.branch_id = _branch_id AND (ur.company_id IS NULL OR b.company_id = ur.company_id))
          )
      )
    );
$function$;

CREATE OR REPLACE FUNCTION private.can_access_creator_company(
  _tenant_id uuid,
  _creator_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT (SELECT auth.uid()) IS NOT NULL
    AND _creator_id IS NOT NULL
    AND (
      EXISTS (SELECT 1 FROM public.super_owners so WHERE so.user_id = (SELECT auth.uid()))
      OR EXISTS (
        SELECT 1 FROM public.user_roles owner_role
        WHERE owner_role.user_id = (SELECT auth.uid())
          AND owner_role.tenant_id = _tenant_id
          AND owner_role.role = 'owner'
          AND owner_role.company_id IS NULL
          AND owner_role.branch_id IS NULL
      )
      OR EXISTS (
        SELECT 1
        FROM public.user_roles viewer
        JOIN public.profiles creator_profile
          ON creator_profile.id = _creator_id AND creator_profile.tenant_id = _tenant_id
        WHERE viewer.user_id = (SELECT auth.uid())
          AND viewer.tenant_id = _tenant_id
          AND viewer.company_id IS NOT NULL
          AND creator_profile.company_id = viewer.company_id
          AND (
            (viewer.branch_id IS NULL AND (
              creator_profile.branch_id IS NULL
              OR private.can_access_branch((SELECT auth.uid()), _tenant_id, creator_profile.branch_id)
            ))
            OR (viewer.branch_id IS NOT NULL AND creator_profile.branch_id = viewer.branch_id)
          )
          AND NOT EXISTS (
            SELECT 1 FROM public.user_roles conflicting_role
            LEFT JOIN public.branches conflicting_branch
              ON conflicting_branch.id = conflicting_role.branch_id
             AND conflicting_branch.tenant_id = conflicting_role.tenant_id
            WHERE conflicting_role.user_id = _creator_id
              AND conflicting_role.tenant_id = _tenant_id
              AND (
                (conflicting_role.company_id IS NOT NULL
                 AND conflicting_role.company_id <> creator_profile.company_id)
                OR (conflicting_role.company_id IS NOT NULL
                    AND conflicting_branch.company_id IS NOT NULL
                    AND conflicting_role.company_id <> conflicting_branch.company_id)
              )
          )
      )
      OR EXISTS (
        SELECT 1
        FROM public.user_roles viewer
        JOIN public.user_roles creator
          ON creator.tenant_id = viewer.tenant_id
         AND creator.company_id = viewer.company_id
        WHERE viewer.user_id = (SELECT auth.uid())
          AND viewer.tenant_id = _tenant_id
          AND viewer.company_id IS NOT NULL
          AND creator.user_id = _creator_id
          AND (viewer.branch_id IS NULL OR creator.branch_id = viewer.branch_id)
          AND NOT EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = _creator_id AND p.tenant_id = _tenant_id
              AND (p.company_id IS NOT NULL OR p.branch_id IS NOT NULL)
          )
          AND (
            SELECT count(DISTINCT coalesce(creator_scope.company_id, creator_branch.company_id))
            FROM public.user_roles creator_scope
            LEFT JOIN public.branches creator_branch
              ON creator_branch.id = creator_scope.branch_id
             AND creator_branch.tenant_id = creator_scope.tenant_id
            WHERE creator_scope.user_id = _creator_id
              AND creator_scope.tenant_id = _tenant_id
              AND coalesce(creator_scope.company_id, creator_branch.company_id) IS NOT NULL
          ) = 1
          AND NOT EXISTS (
            SELECT 1
            FROM public.user_roles conflicting_role
            JOIN public.branches conflicting_branch
              ON conflicting_branch.id = conflicting_role.branch_id
             AND conflicting_branch.tenant_id = conflicting_role.tenant_id
            WHERE conflicting_role.user_id = _creator_id
              AND conflicting_role.tenant_id = _tenant_id
              AND conflicting_role.company_id IS NOT NULL
              AND conflicting_branch.company_id IS NOT NULL
              AND conflicting_role.company_id <> conflicting_branch.company_id
          )
          AND NOT EXISTS (
            SELECT 1 FROM public.user_roles creator_owner
            WHERE creator_owner.user_id = _creator_id
              AND creator_owner.tenant_id = _tenant_id
              AND creator_owner.role = 'owner'
              AND creator_owner.company_id IS NULL
              AND creator_owner.branch_id IS NULL
          )
      )
    );
$function$;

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


commit;

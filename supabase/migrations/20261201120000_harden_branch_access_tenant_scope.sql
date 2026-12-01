-- A tenant-wide owner and Super Owner may access only branch rows
-- that actually belong to the requested tenant. Preserve the existing
-- branchless-record semantics for those two tenant-wide roles.
BEGIN;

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
      (
        _branch_id IS NULL
        AND (
          EXISTS (
            SELECT 1 FROM public.super_owners so
            WHERE so.user_id = _user_id
          )
          OR EXISTS (
            SELECT 1 FROM public.user_roles tenant_owner
            WHERE tenant_owner.user_id = _user_id
              AND tenant_owner.tenant_id = _tenant_id
              AND tenant_owner.role = 'owner'
              AND tenant_owner.company_id IS NULL
              AND tenant_owner.branch_id IS NULL
          )
        )
      )
      OR (
        _branch_id IS NOT NULL
        AND EXISTS (
          SELECT 1
          FROM public.branches b
          WHERE b.id = _branch_id
            AND b.tenant_id = _tenant_id
            AND (
              EXISTS (
                SELECT 1 FROM public.super_owners so
                WHERE so.user_id = _user_id
              )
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
                WHERE ur.user_id = _user_id
                  AND ur.tenant_id = _tenant_id
                  AND (
                    (
                      ur.role IN ('owner', 'manager', 'accountant')
                      AND ur.branch_id IS NULL
                      AND (
                        (ur.company_id IS NOT NULL AND b.company_id = ur.company_id)
                        OR (ur.company_id IS NULL AND b.company_id IS NULL)
                      )
                    )
                    OR (
                      ur.branch_id = _branch_id
                      AND (ur.company_id IS NULL OR b.company_id = ur.company_id)
                    )
                  )
              )
            )
        )
      )
    );
$function$;

COMMENT ON FUNCTION private.can_access_branch(uuid, uuid, uuid) IS
  'Validates the branch belongs to the requested tenant before granting Super Owner, tenant-owner, company, or branch-scoped access; null branch remains tenant-wide only for Super Owners and tenant owners.';

COMMIT;

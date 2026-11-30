BEGIN;
SELECT plan(9);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_trigger t
    JOIN pg_class c ON c.oid=t.tgrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND c.relname='sales'
      AND t.tgname='trg_enforce_sale_create_authorization'
      AND NOT t.tgisinternal
      AND (t.tgtype & 2) = 2
      AND (t.tgtype & 4) = 4
  ),
  'sales has a BEFORE INSERT authorization trigger'
);

SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE oid='private.enforce_sale_create_authorization()'::regprocedure),
  true,
  'sale authorization trigger function is SECURITY DEFINER'
);

SELECT ok(
  (SELECT array_to_string(proconfig, ',') LIKE '%search_path=pg_catalog, public, private, auth, pg_temp%'
   FROM pg_proc WHERE oid='private.enforce_sale_create_authorization()'::regprocedure),
  'sale authorization trigger function pins its search_path'
);

SELECT like(
  (SELECT prosrc FROM pg_proc WHERE oid='private.enforce_sale_create_authorization()'::regprocedure),
  '%NEW.cashier_id IS DISTINCT FROM v_actor_id%',
  'sale cashier must match the authenticated actor'
);

SELECT like(
  (SELECT prosrc FROM pg_proc WHERE oid='private.enforce_sale_create_authorization()'::regprocedure),
  '%public.has_permission(v_actor_id, NEW.tenant_id, ''pos.create_sale'')%',
  'sale insertion requires the POS create permission'
);

SELECT like(
  (SELECT prosrc FROM pg_proc WHERE oid='private.enforce_sale_create_authorization()'::regprocedure),
  '%private.can_access_branch(v_actor_id, NEW.tenant_id, NEW.branch_id)%',
  'sale insertion requires branch scope'
);

SELECT like(
  (SELECT prosrc FROM pg_proc WHERE oid='private.enforce_sale_create_authorization()'::regprocedure),
  '%b.is_active = true%',
  'sale insertion rejects inactive branches'
);

SELECT ok(
  NOT has_function_privilege('anon', 'private.enforce_sale_create_authorization()', 'EXECUTE'),
  'anon cannot invoke the trigger function directly'
);

SELECT like(
  (SELECT prosrc FROM pg_proc WHERE oid='private.enforce_sale_create_authorization()'::regprocedure),
  '%session_user IN (''postgres'', ''supabase_admin'')%',
  'trusted database maintenance and service-role inserts remain supported'
);

SELECT * FROM finish();
ROLLBACK;

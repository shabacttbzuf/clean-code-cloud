BEGIN;
SELECT plan(10);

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

SELECT ok(
  (SELECT position('NEW.cashier_id IS DISTINCT FROM v_actor_id' in prosrc) > 0
   FROM pg_proc WHERE oid='private.enforce_sale_create_authorization()'::regprocedure),
  'sale cashier must match the authenticated actor'
);

SELECT ok(
  (SELECT position('public.has_permission(v_actor_id, NEW.tenant_id, ''pos.create_sale'')' in prosrc) > 0
   FROM pg_proc WHERE oid='private.enforce_sale_create_authorization()'::regprocedure),
  'sale insertion requires the POS create permission'
);

SELECT ok(
  (SELECT position('private.can_access_branch(v_actor_id, NEW.tenant_id, NEW.branch_id)' in prosrc) > 0
   FROM pg_proc WHERE oid='private.enforce_sale_create_authorization()'::regprocedure),
  'sale insertion requires branch scope'
);

SELECT ok(
  (SELECT position('b.is_active = true' in prosrc) > 0
   FROM pg_proc WHERE oid='private.enforce_sale_create_authorization()'::regprocedure),
  'sale insertion rejects inactive branches'
);

SELECT ok(
  NOT has_function_privilege('anon', 'private.enforce_sale_create_authorization()', 'EXECUTE'),
  'anon cannot invoke the trigger function directly'
);

SELECT ok(
  (SELECT position('session_user IN (''postgres'', ''supabase_admin'')' in prosrc) > 0
   FROM pg_proc WHERE oid='private.enforce_sale_create_authorization()'::regprocedure),
  'trusted database maintenance and service-role inserts remain supported'
);

SELECT ok(
  (SELECT position('auth.jwt()' in prosrc) > 0 AND position('auth.role()' in prosrc) = 0
   FROM pg_proc WHERE oid='private.enforce_sale_create_authorization()'::regprocedure),
  'trigger reads the trusted JWT role claim without deprecated auth.role()'
);

SELECT * FROM finish();
ROLLBACK;

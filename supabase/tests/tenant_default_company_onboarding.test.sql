BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(5);

SELECT ok(
  to_regprocedure('private.create_tenant_with_owner(text,text,numeric)') IS NOT NULL,
  'private tenant onboarding implementation exists'
);

SELECT ok(
  (SELECT prosecdef FROM pg_proc WHERE oid='private.create_tenant_with_owner(text,text,numeric)'::regprocedure),
  'tenant onboarding implementation remains SECURITY DEFINER'
);

SELECT ok(
  NOT (SELECT prosecdef FROM pg_proc WHERE oid='public.create_tenant_with_owner(text,text,numeric)'::regprocedure),
  'public tenant onboarding endpoint remains SECURITY INVOKER'
);

SELECT ok(
  position('INSERT INTO public.companies' IN pg_get_functiondef('private.create_tenant_with_owner(text,text,numeric)'::regprocedure)) > 0,
  'tenant onboarding creates a default company in the same transaction'
);

SELECT ok(
  has_function_privilege('authenticated','public.create_tenant_with_owner(text,text,numeric)'::regprocedure,'EXECUTE')
  AND has_function_privilege('authenticated','private.create_tenant_with_owner(text,text,numeric)'::regprocedure,'EXECUTE'),
  'authenticated owner can call the public wrapper and its private implementation'
);

SELECT * FROM finish();
ROLLBACK;

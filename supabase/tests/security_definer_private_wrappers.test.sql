-- SECURITY DEFINER implementations must not remain callable from exposed public schema.
BEGIN;
SELECT plan(17);

SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.prosecdef
      AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
      AND p.oid NOT IN ('public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)'::regprocedure,
           'public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)'::regprocedure,
           'public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid)'::regprocedure,
           'public.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)'::regprocedure)
  ),
  'No unreviewed authenticated-callable SECURITY DEFINER functions remain in public'
);

SELECT ok(
  EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'private'),
  'Private schema exists'
);

SELECT ok(
  has_function_privilege('authenticated', 'public.create_sale_with_items(uuid,uuid,uuid,uuid,numeric,payment_method,jsonb)'::regprocedure, 'EXECUTE'),
  'POS sale RPC remains callable through public invoker wrapper'
);

SELECT ok(
  NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public.create_sale_with_items(uuid,uuid,uuid,uuid,numeric,payment_method,jsonb)'::regprocedure),
  'POS public wrapper executes as invoker'
);

SELECT ok(
  (SELECT prosecdef FROM pg_proc WHERE oid = 'private.create_sale_with_items(uuid,uuid,uuid,uuid,numeric,payment_method,jsonb)'::regprocedure),
  'Privileged POS implementation remains private SECURITY DEFINER'
);


SELECT ok(
  has_function_privilege('authenticated', 'public.record_marketing_campaign_event(uuid,text)'::regprocedure, 'EXECUTE'),
  'Campaign event RPC remains callable through the public invoker wrapper'
);

SELECT ok(
  NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public.record_marketing_campaign_event(uuid,text)'::regprocedure),
  'Campaign event public wrapper executes as invoker'
);

SELECT ok(
  (SELECT prosecdef FROM pg_proc WHERE oid = 'private.record_marketing_campaign_event(uuid,text)'::regprocedure),
  'Campaign event privileged implementation remains in private schema'
);

SELECT ok(
  has_function_privilege('authenticated', 'public.get_marketing_campaign_analytics(uuid)'::regprocedure, 'EXECUTE'),
  'Campaign analytics RPC remains callable through the public invoker wrapper'
);

SELECT ok(
  NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public.get_marketing_campaign_analytics(uuid)'::regprocedure),
  'Campaign analytics public wrapper executes as invoker'
);

SELECT ok(
  (SELECT prosecdef FROM pg_proc WHERE oid = 'private.get_marketing_campaign_analytics(uuid)'::regprocedure),
  'Campaign analytics privileged implementation remains in private schema'
);


SELECT ok(
  has_function_privilege('authenticated', 'public.create_purchase_with_items(uuid,uuid,uuid,uuid,text,text,jsonb)'::regprocedure, 'EXECUTE')
  AND NOT (SELECT prosecdef FROM pg_proc WHERE oid='public.create_purchase_with_items(uuid,uuid,uuid,uuid,text,text,jsonb)'::regprocedure),
  'Purchase receiving RPC remains callable through a public invoker wrapper'
);

SELECT ok(
  (SELECT prosecdef FROM pg_proc WHERE oid='private.create_purchase_with_items(uuid,uuid,uuid,uuid,text,text,jsonb)'::regprocedure),
  'Purchase receiving implementation is private SECURITY DEFINER'
);

SELECT ok(
  has_function_privilege('authenticated', 'public.create_purchase_return(uuid,uuid,text,jsonb)'::regprocedure, 'EXECUTE')
  AND NOT (SELECT prosecdef FROM pg_proc WHERE oid='public.create_purchase_return(uuid,uuid,text,jsonb)'::regprocedure),
  'Purchase return RPC remains callable through a public invoker wrapper'
);

SELECT ok(
  (SELECT prosecdef FROM pg_proc WHERE oid='private.create_purchase_return(uuid,uuid,text,jsonb)'::regprocedure),
  'Purchase return implementation is private SECURITY DEFINER'
);


SELECT ok(
  (SELECT prosecdef FROM pg_proc WHERE oid='public.log_audit_change()'::regprocedure)
  AND NOT has_function_privilege('authenticated', 'public.log_audit_change()'::regprocedure, 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.log_audit_change()'::regprocedure, 'EXECUTE')
  AND EXISTS (
    SELECT 1 FROM pg_proc p
    CROSS JOIN LATERAL unnest(coalesce(p.proconfig, ARRAY[]::text[])) AS setting(value)
    WHERE p.oid='public.log_audit_change()'::regprocedure
      AND setting.value = 'search_path=pg_catalog, public'
  ),
  'Audit trigger remains SECURITY DEFINER, trigger-only, and uses a pinned safe search_path'
);

SELECT ok(
  (
    SELECT count(*) = 4
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public'
      AND p.oid IN ('public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)'::regprocedure,
           'public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)'::regprocedure,
           'public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid)'::regprocedure,
           'public.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)'::regprocedure)
      AND p.prosecdef
      AND has_function_privilege('authenticated',p.oid,'EXECUTE')
      AND NOT has_function_privilege('anon',p.oid,'EXECUTE')
      AND p.prosrc ILIKE '%auth.uid()%'
      AND EXISTS (
        SELECT 1 FROM unnest(coalesce(p.proconfig,ARRAY[]::text[])) cfg
        WHERE cfg LIKE 'search_path=pg_catalog, public, private, auth, pg_temp%'
      )
  ),
  'Each public idempotency definer wrapper binds auth.uid, pins search_path, and is authenticated-only'
);

SELECT * FROM finish();
ROLLBACK;

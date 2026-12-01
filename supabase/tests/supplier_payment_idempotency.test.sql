BEGIN;
SELECT plan(18);

SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='supplier_payments' AND column_name='idempotency_key' AND data_type='uuid'), 'supplier payments store UUID idempotency keys');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='supplier_payments' AND column_name='idempotency_hash' AND data_type='text'), 'supplier payments store request fingerprints');
SELECT ok(EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND tablename='supplier_payments' AND indexname='supplier_payments_tenant_actor_idempotency_key_uidx'), 'supplier payment keys are unique per tenant and actor');
SELECT ok(to_regprocedure('private.supplier_payment_request_hash(uuid,uuid,uuid,uuid,numeric,text,uuid,text,text)') IS NOT NULL, 'supplier payment fingerprint helper exists');
SELECT ok(to_regprocedure('public.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)') IS NOT NULL, 'idempotent supplier payment RPC exists');

SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='public.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)'::regprocedure), false, 'public supplier payment wrapper is SECURITY INVOKER');
SELECT alike((SELECT proconfig::text FROM pg_proc WHERE oid='public.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)'::regprocedure), '%search_path=pg_catalog, public, private, auth, pg_temp%', 'supplier payment wrapper pins a safe search_path');

SELECT ok(has_function_privilege('authenticated','public.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)','EXECUTE'), 'authenticated users can execute supplier payment wrapper');
SELECT ok(NOT has_function_privilege('anon','public.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)','EXECUTE'), 'anon cannot execute supplier payment wrapper');

SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)'::regprocedure), '%pg_advisory_xact_lock%', 'supplier payment retries serialize on request key');
SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)'::regprocedure), '%idempotency_hash IS DISTINCT FROM v_request_hash%', 'supplier payment key reuse with different payload is rejected');
SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)'::regprocedure), '%v_supplier.is_active%', 'supplier payment requires an active supplier');
SELECT ok(
  EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='trg_guard_supplier_payments_idempotency_insert' AND NOT tgisinternal)
  AND EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='trg_guard_supplier_payments_idempotency_metadata' AND NOT tgisinternal)
  AND EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='validate_supplier_payment_cash_session' AND NOT tgisinternal),
  'metadata guards and original cash-session validation trigger remain installed'
);


SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='private.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)'::regprocedure),
  '%v_session.status <> ''open''%',
  'cash supplier payments require an open session belonging to the selected branch'
);
SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='private.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)'::regprocedure),
  '%v_session.cashier_id <> v_actor_id%',
  'cash supplier payments cannot use another cashier session without tenant admin authority'
);
SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='private.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)'::regprocedure),
  '%NOT v_supplier.is_active%',
  'inactive suppliers cannot receive new payments'
);

SELECT ok(
  position('RETURN v_payment' IN (SELECT prosrc FROM pg_proc WHERE oid='private.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)'::regprocedure))
  < position('v_session.status <> ''open''' IN (SELECT prosrc FROM pg_proc WHERE oid='private.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)'::regprocedure)),
  'a committed idempotent retry returns before checking mutable cash-session state'
);

SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='private.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)'::regprocedure), true, 'private supplier payment implementation remains SECURITY DEFINER');

SELECT * FROM finish();
ROLLBACK;

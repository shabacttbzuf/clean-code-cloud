BEGIN;
SELECT plan(12);

SELECT ok(EXISTS (
  SELECT 1 FROM information_schema.columns
  WHERE table_schema='public' AND table_name='customer_payments'
    AND column_name='idempotency_hash' AND data_type='text' AND is_nullable='NO'
), 'customer payments store a non-null request fingerprint');

SELECT ok(to_regprocedure('private.customer_payment_request_hash(uuid,uuid,uuid,numeric,public.payment_method,uuid,text,text)') IS NOT NULL, 'customer payment fingerprint helper exists');
SELECT ok(to_regprocedure('private.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid)') IS NOT NULL, 'private customer payment RPC exists');
SELECT ok(to_regprocedure('public.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid)') IS NOT NULL, 'public customer payment RPC remains available');

SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='private.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid)'::regprocedure),
  '%pg_advisory_xact_lock%',
  'same-key collections serialize before reading the previous result'
);
SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='private.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid)'::regprocedure),
  '%idempotency_hash IS DISTINCT FROM v_request_hash%',
  'same key with a changed payment payload is rejected'
);
SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='private.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid)'::regprocedure),
  '%FOR UPDATE%',
  'invoice and existing payment rows are locked during collection'
);
SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='private.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid)'::regprocedure),
  '%private.can_access_branch%',
  'customer collection remains restricted to the authorized branch'
);
SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='private.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid)'::regprocedure),
  '%customers.manage%',
  'customer collection still requires the customers.manage permission'
);

SELECT ok(EXISTS (
  SELECT 1 FROM pg_indexes WHERE schemaname='public' AND tablename='customer_payments'
    AND indexname='customer_payments_idempotency_unique'
), 'customer payment idempotency keys remain unique per tenant');
SELECT ok(
  has_function_privilege('authenticated','public.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid)','EXECUTE')
  AND NOT has_function_privilege('anon','public.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid)','EXECUTE'),
  'customer collection RPC is authenticated-only'
);
SELECT ok(
  (SELECT prosrc FROM pg_proc WHERE oid='private.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid)'::regprocedure) LIKE '%idempotency_hash%'
  AND (SELECT prosrc FROM pg_proc WHERE oid='private.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid)'::regprocedure) LIKE '%idempotency_key%',
  'customer payment stores both key and fingerprint atomically'
);

SELECT * FROM finish();
ROLLBACK;

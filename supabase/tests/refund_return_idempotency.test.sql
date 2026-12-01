BEGIN;
SELECT plan(22);

SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='sale_refunds' AND column_name='idempotency_key' AND data_type='uuid'), 'sale refunds store UUID idempotency keys');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='sale_refunds' AND column_name='idempotency_hash' AND data_type='text'), 'sale refunds store request fingerprints');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='purchase_returns' AND column_name='idempotency_key' AND data_type='uuid'), 'purchase returns store UUID idempotency keys');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='purchase_returns' AND column_name='idempotency_hash' AND data_type='text'), 'purchase returns store request fingerprints');

SELECT ok(EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND tablename='sale_refunds' AND indexname='sale_refunds_tenant_actor_idempotency_key_uidx'), 'refund idempotency keys are unique per tenant and actor');
SELECT ok(EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND tablename='purchase_returns' AND indexname='purchase_returns_tenant_actor_idempotency_key_uidx'), 'supplier-return idempotency keys are unique per tenant and actor');

SELECT ok((SELECT prosrc LIKE '%extensions.digest%' FROM pg_proc WHERE oid='private.sale_refund_request_hash(uuid,uuid,text,public.payment_method,jsonb)'::regprocedure), 'refund request fingerprint uses SHA-256');
SELECT ok((SELECT prosrc LIKE '%extensions.digest%' FROM pg_proc WHERE oid='private.purchase_return_request_hash(uuid,uuid,text,jsonb)'::regprocedure), 'supplier-return request fingerprint uses SHA-256');
SELECT ok(to_regprocedure('public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)') IS NOT NULL, 'idempotent refund RPC exists');
SELECT ok(to_regprocedure('public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)') IS NOT NULL, 'idempotent supplier-return RPC exists');

SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)'::regprocedure), false, 'public refund wrapper is SECURITY INVOKER');
SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)'::regprocedure), false, 'public supplier-return wrapper is SECURITY INVOKER');

SELECT ok(has_function_privilege('authenticated','public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)','EXECUTE'), 'authenticated users can execute refund wrapper');
SELECT ok(has_function_privilege('authenticated','public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)','EXECUTE'), 'authenticated users can execute supplier-return wrapper');
SELECT ok(NOT has_function_privilege('anon','public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)','EXECUTE'), 'anon cannot execute refund wrapper');
SELECT ok(NOT has_function_privilege('anon','public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)','EXECUTE'), 'anon cannot execute supplier-return wrapper');

SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)'::regprocedure), '%pg_advisory_xact_lock%', 'refund retries serialize on the request key');
SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)'::regprocedure), '%idempotency_hash IS DISTINCT FROM v_request_hash%', 'supplier-return retries reject key reuse with different payload');

SELECT ok(NOT has_table_privilege('authenticated','private.idempotency_write_contexts','INSERT'), 'authenticated cannot forge refund or return idempotency capabilities');
SELECT ok(NOT has_table_privilege('authenticated','private.idempotency_write_contexts','SELECT'), 'authenticated cannot inspect private idempotency capabilities');

SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='private.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)'::regprocedure), true, 'private refund implementation remains SECURITY DEFINER');
SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='private.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)'::regprocedure), true, 'private supplier-return implementation remains SECURITY DEFINER');

SELECT * FROM finish();
ROLLBACK;

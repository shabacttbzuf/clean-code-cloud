BEGIN;
SELECT plan(18);

SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='sale_refunds' AND column_name='idempotency_key' AND data_type='uuid'), 'sale refunds store UUID idempotency keys');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='sale_refunds' AND column_name='idempotency_hash' AND data_type='text'), 'sale refunds store request fingerprints');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='purchase_returns' AND column_name='idempotency_key' AND data_type='uuid'), 'purchase returns store UUID idempotency keys');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='purchase_returns' AND column_name='idempotency_hash' AND data_type='text'), 'purchase returns store request fingerprints');

SELECT ok(EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND indexname='sale_refunds_tenant_actor_idempotency_key_uidx'), 'refund idempotency key is unique per tenant and actor');
SELECT ok(EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND indexname='purchase_returns_tenant_actor_idempotency_key_uidx'), 'supplier-return idempotency key is unique per tenant and actor');

SELECT ok(to_regprocedure('public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)') IS NOT NULL, 'idempotent sale-refund RPC exists');
SELECT ok(to_regprocedure('public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)') IS NOT NULL, 'idempotent supplier-return RPC exists');
SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)'::regprocedure), true, 'refund RPC is SECURITY DEFINER');
SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)'::regprocedure), true, 'supplier-return RPC is SECURITY DEFINER');

SELECT ok(has_function_privilege('authenticated','public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)','EXECUTE'), 'authenticated can execute guarded refund RPC');
SELECT ok(has_function_privilege('authenticated','public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)','EXECUTE'), 'authenticated can execute guarded supplier-return RPC');
SELECT ok(NOT has_function_privilege('anon','public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)','EXECUTE'), 'anon cannot execute refund RPC');
SELECT ok(NOT has_function_privilege('anon','public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)','EXECUTE'), 'anon cannot execute supplier-return RPC');

SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='trg_guard_sale_refunds_idempotency_insert' AND NOT tgisinternal), 'refund insert cannot supply forged idempotency metadata');
SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='trg_guard_purchase_returns_idempotency_insert' AND NOT tgisinternal), 'supplier-return insert cannot supply forged idempotency metadata');

SELECT ok(to_regclass('private.idempotency_write_contexts') IS NOT NULL, 'private one-time idempotency write context table exists');
SELECT ok(NOT has_table_privilege('authenticated','private.idempotency_write_contexts','INSERT'), 'authenticated cannot forge private idempotency write capabilities');

SELECT * FROM finish();
ROLLBACK;

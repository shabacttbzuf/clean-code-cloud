BEGIN;
SELECT plan(51);

SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='sales' AND column_name='idempotency_key' AND data_type='uuid'), 'sales stores a UUID idempotency key');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='sales' AND column_name='idempotency_hash' AND data_type='text'), 'sales stores a request fingerprint');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='purchases' AND column_name='idempotency_key' AND data_type='uuid'), 'purchases stores a UUID idempotency key');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='purchases' AND column_name='idempotency_hash' AND data_type='text'), 'purchases stores a request fingerprint');

SELECT ok(EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND tablename='sales' AND indexname='sales_tenant_cashier_idempotency_key_uidx' AND indexdef ILIKE '%UNIQUE%idempotency_key%'), 'POS idempotency keys are unique per tenant and cashier');
SELECT ok(EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND tablename='purchases' AND indexname='purchases_tenant_user_idempotency_key_uidx' AND indexdef ILIKE '%UNIQUE%idempotency_key%'), 'purchase idempotency keys are unique per tenant and user');

SELECT ok((SELECT prosrc LIKE '%extensions.digest%' FROM pg_proc WHERE oid='private.pos_request_hash(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)'::regprocedure), 'POS request fingerprint uses SHA-256');
SELECT ok((SELECT prosrc LIKE '%extensions.digest%' FROM pg_proc WHERE oid='private.purchase_request_hash(uuid,uuid,uuid,uuid,text,text,jsonb)'::regprocedure), 'purchase request fingerprint uses SHA-256');

SELECT ok(to_regprocedure('private.pos_request_hash(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)') IS NOT NULL, 'POS canonical request hash helper exists');
SELECT ok(to_regprocedure('private.purchase_request_hash(uuid,uuid,uuid,uuid,text,text,jsonb)') IS NOT NULL, 'purchase canonical request hash helper exists');

SELECT ok(to_regprocedure('public.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)') IS NOT NULL, 'idempotent POS checkout RPC exists');
SELECT ok(to_regprocedure('public.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)') IS NOT NULL, 'idempotent promotion checkout RPC exists');
SELECT ok(to_regprocedure('public.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)') IS NOT NULL, 'idempotent purchase creation RPC exists');

SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='private.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)'::regprocedure), true, 'private POS worker is SECURITY DEFINER');
SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='private.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)'::regprocedure), true, 'private promotional POS worker is SECURITY DEFINER');
SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='private.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)'::regprocedure), true, 'private purchase worker is SECURITY DEFINER');

SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='public.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)'::regprocedure), false, 'public POS RPC is SECURITY INVOKER');
SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='public.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)'::regprocedure), false, 'public promotional POS RPC is SECURITY INVOKER');
SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='public.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)'::regprocedure), false, 'public purchase RPC is SECURITY INVOKER');

SELECT ok((SELECT array_to_string(proconfig, ',') LIKE '%search_path=pg_catalog, public, private, auth, pg_temp%' FROM pg_proc WHERE oid='private.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)'::regprocedure), 'private POS worker pins its search_path');
SELECT ok((SELECT array_to_string(proconfig, ',') LIKE '%search_path=pg_catalog, public, private, auth, pg_temp%' FROM pg_proc WHERE oid='private.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)'::regprocedure), 'private promotional POS worker pins its search_path');
SELECT ok((SELECT array_to_string(proconfig, ',') LIKE '%search_path=pg_catalog, public, private, auth, pg_temp%' FROM pg_proc WHERE oid='private.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)'::regprocedure), 'private purchase worker pins its search_path');

SELECT ok(NOT has_function_privilege('anon', 'private.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)', 'EXECUTE'), 'anon cannot execute private POS worker');
SELECT ok(NOT has_function_privilege('anon', 'private.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)', 'EXECUTE'), 'anon cannot execute private promotional POS worker');
SELECT ok(NOT has_function_privilege('anon', 'private.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)', 'EXECUTE'), 'anon cannot execute private purchase worker');
SELECT ok(has_function_privilege('authenticated', 'private.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)', 'EXECUTE'), 'authenticated can call private POS worker through its public invoker wrapper');
SELECT ok(has_function_privilege('authenticated', 'private.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)', 'EXECUTE'), 'authenticated can call private promotional POS worker through its public invoker wrapper');
SELECT ok(has_function_privilege('authenticated', 'private.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)', 'EXECUTE'), 'authenticated can call private purchase worker through its public invoker wrapper');

SELECT ok((SELECT prosrc LIKE '%private.create_pos_order_idempotent%' FROM pg_proc WHERE oid='public.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)'::regprocedure), 'public POS RPC delegates to private worker');
SELECT ok((SELECT prosrc LIKE '%private.create_pos_order_with_promotion_idempotent%' FROM pg_proc WHERE oid='public.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)'::regprocedure), 'public promotional POS RPC delegates to private worker');
SELECT ok((SELECT prosrc LIKE '%private.create_purchase_with_items_idempotent%' FROM pg_proc WHERE oid='public.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)'::regprocedure), 'public purchase RPC delegates to private worker');

SELECT ok((SELECT array_to_string(proconfig, ',') LIKE '%search_path=pg_catalog, public, private, auth, pg_temp%' FROM pg_proc WHERE oid='public.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)'::regprocedure), 'POS wrapper pins its search_path');
SELECT ok((SELECT array_to_string(proconfig, ',') LIKE '%search_path=pg_catalog, public, private, auth, pg_temp%' FROM pg_proc WHERE oid='public.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)'::regprocedure), 'purchase wrapper pins its search_path');

SELECT ok(NOT has_function_privilege('anon', 'public.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)', 'EXECUTE'), 'anon cannot execute POS idempotency RPC');
SELECT ok(NOT has_function_privilege('anon', 'public.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)', 'EXECUTE'), 'anon cannot execute promotion idempotency RPC');
SELECT ok(NOT has_function_privilege('anon', 'public.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)', 'EXECUTE'), 'anon cannot execute purchase idempotency RPC');

SELECT ok(has_function_privilege('authenticated', 'public.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)', 'EXECUTE'), 'authenticated can execute POS idempotency RPC');
SELECT ok(has_function_privilege('authenticated', 'public.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)', 'EXECUTE'), 'authenticated can execute promotion idempotency RPC');
SELECT ok(has_function_privilege('authenticated', 'public.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)', 'EXECUTE'), 'authenticated can execute purchase idempotency RPC');

SELECT ok((SELECT prosrc LIKE '%pg_advisory_xact_lock%' FROM pg_proc WHERE oid='private.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)'::regprocedure), 'POS retries serialize on the idempotency key');
SELECT ok((SELECT prosrc LIKE '%idempotency_hash IS DISTINCT FROM%' FROM pg_proc WHERE oid='private.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)'::regprocedure), 'promotion retries reject a reused key with a different payload');
SELECT ok((SELECT prosrc LIKE '%pg_advisory_xact_lock%' FROM pg_proc WHERE oid='private.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)'::regprocedure), 'purchase retries serialize on the idempotency key');

SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='trg_guard_sales_idempotency_metadata' AND NOT tgisinternal), 'sales idempotency metadata has an immutability trigger');
SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='trg_guard_purchases_idempotency_metadata' AND NOT tgisinternal), 'purchase idempotency metadata has an immutability trigger');
SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='private.guard_idempotency_metadata_update()'::regprocedure), true, 'idempotency metadata guard is SECURITY DEFINER');
SELECT ok((SELECT prosrc LIKE '%private.idempotency_write_contexts%' AND prosrc NOT LIKE '%current_setting%' FROM pg_proc WHERE oid='private.guard_idempotency_metadata_update()'::regprocedure), 'idempotency metadata guard requires a private transaction capability, not a client-settable GUC');
SELECT ok((SELECT prosrc LIKE '%idempotency_write_contexts%' FROM pg_proc WHERE oid='private.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)'::regprocedure), 'POS worker creates a private one-time idempotency write capability');
SELECT ok((SELECT prosrc LIKE '%idempotency_write_contexts%' FROM pg_proc WHERE oid='private.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)'::regprocedure), 'purchase worker creates a private one-time idempotency write capability');

SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='trg_guard_sales_idempotency_insert' AND NOT tgisinternal), 'sales insert cannot supply a forged idempotency key');
SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='trg_guard_purchases_idempotency_insert' AND NOT tgisinternal), 'purchase insert cannot supply a forged idempotency key');

SELECT ok((SELECT prosrc LIKE '%idempotency_write_contexts%' FROM pg_proc WHERE oid='private.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)'::regprocedure), 'promotion worker creates a private one-time idempotency write capability');
SELECT * FROM finish();
ROLLBACK;

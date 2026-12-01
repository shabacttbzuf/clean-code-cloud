BEGIN;
SELECT plan(12);

SELECT ok(to_regclass('private.idempotency_write_contexts') IS NOT NULL, 'private one-time metadata context table exists');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='private' AND table_name='idempotency_write_contexts' AND column_name='transaction_id'), 'context records are transaction scoped');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='private' AND table_name='idempotency_write_contexts' AND column_name='backend_pid'), 'context records are backend scoped');
SELECT ok(NOT has_table_privilege('authenticated','private.idempotency_write_contexts','INSERT'), 'authenticated cannot forge metadata capabilities');
SELECT ok(NOT has_table_privilege('anon','private.idempotency_write_contexts','INSERT'), 'anon cannot forge metadata capabilities');
SELECT ok(NOT has_table_privilege('service_role','private.idempotency_write_contexts','INSERT'), 'service role cannot directly forge metadata capabilities');

SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='private.guard_idempotency_metadata_update()'::regprocedure), true, 'metadata guard runs as a trusted definer');
SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.guard_idempotency_metadata_update()'::regprocedure), '%txid_current()%', 'metadata guard checks the current transaction');
SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.guard_idempotency_metadata_update()'::regprocedure), '%pg_backend_pid()%', 'metadata guard checks the current backend');
SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.guard_idempotency_metadata_update()'::regprocedure), '%DELETE FROM private.idempotency_write_contexts%', 'metadata guard consumes the one-time capability');
SELECT ok((SELECT prosrc NOT LIKE '%current_setting%' FROM pg_proc WHERE oid='private.guard_idempotency_metadata_update()'::regprocedure), 'metadata guard does not trust client-settable custom GUCs');

SELECT ok(
  (SELECT position('INSERT INTO private.idempotency_write_contexts' in prosrc) > 0 FROM pg_proc WHERE oid='private.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)'::regprocedure)
  AND (SELECT position('INSERT INTO private.idempotency_write_contexts' in prosrc) > 0 FROM pg_proc WHERE oid='private.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)'::regprocedure)
  AND (SELECT position('INSERT INTO private.idempotency_write_contexts' in prosrc) > 0 FROM pg_proc WHERE oid='private.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)'::regprocedure)
  AND (SELECT position('INSERT INTO private.idempotency_write_contexts' in prosrc) > 0 FROM pg_proc WHERE oid='private.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)'::regprocedure)
  AND (SELECT position('INSERT INTO private.idempotency_write_contexts' in prosrc) > 0 FROM pg_proc WHERE oid='private.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid)'::regprocedure),
  'all idempotency wrappers register a transaction-bound one-time capability'
);

SELECT * FROM finish();
ROLLBACK;

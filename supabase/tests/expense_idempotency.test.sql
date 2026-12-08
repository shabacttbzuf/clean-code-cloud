BEGIN;
SELECT plan(27);

SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='expenses' AND column_name='idempotency_key' AND data_type='uuid'), 'expenses store UUID idempotency keys');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='expenses' AND column_name='idempotency_hash' AND data_type='text'), 'expenses store request fingerprints');
SELECT ok(EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND tablename='expenses' AND indexname='expenses_tenant_user_idempotency_key_uidx'), 'expense idempotency keys are unique per tenant and creator');
SELECT ok(to_regprocedure('private.expense_request_hash(uuid,uuid,uuid,numeric,uuid,text,date)') IS NOT NULL, 'expense request fingerprint helper exists');
SELECT ok(to_regprocedure('public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid)') IS NOT NULL, 'idempotent expense creation RPC exists');

SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid)'::regprocedure), false, 'public expense wrapper is SECURITY INVOKER');
SELECT alike((SELECT proconfig::text FROM pg_proc WHERE oid='public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid)'::regprocedure), '%search_path=pg_catalog, public, private, auth, pg_temp%', 'expense wrapper pins its search_path');

SELECT ok(has_function_privilege('authenticated','public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid,public.payment_method,uuid)','EXECUTE'), 'authenticated users can execute cash-aware expense wrapper');
SELECT ok(NOT has_function_privilege('anon','public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid,public.payment_method,uuid)','EXECUTE'), 'anon cannot execute cash-aware expense wrapper');

SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid,public.payment_method,uuid)'::regprocedure), '%pg_advisory_xact_lock%', 'expense retries serialize on the request key');
SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid,public.payment_method,uuid)'::regprocedure), '%idempotency_hash IS DISTINCT FROM v_request_hash%', 'expense retries reject key reuse with a different payload');
SELECT ok(
  EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='trg_guard_expenses_idempotency_insert' AND NOT tgisinternal)
  AND EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='trg_guard_expenses_idempotency_metadata' AND NOT tgisinternal),
  'expense idempotency metadata cannot be forged or changed directly'
);

SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid,public.payment_method,uuid)'::regprocedure), '%INSERT INTO private.idempotency_write_contexts%', 'expense wrapper registers a one-time private metadata write capability');

SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='private.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid,public.payment_method,uuid)'::regprocedure), true, 'private expense implementation remains SECURITY DEFINER');
SELECT ok(has_function_privilege('authenticated','private.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid,public.payment_method,uuid)'::regprocedure,'EXECUTE'), 'authenticated can invoke private expense worker through the invoker wrapper');


SELECT ok(NOT has_function_privilege('authenticated','public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid)','EXECUTE'), 'legacy eight-argument expense RPC is disabled to prevent untracked expenses');
SELECT ok(to_regprocedure('public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid,public.payment_method,uuid)') IS NOT NULL, 'cash-aware expense RPC exists');
SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid,public.payment_method,uuid)'::regprocedure), false, 'cash-aware expense wrapper is SECURITY INVOKER');
SELECT ok(has_function_privilege('authenticated','public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid,public.payment_method,uuid)','EXECUTE'), 'authenticated can execute cash-aware expense RPC');
SELECT ok(NOT has_function_privilege('anon','public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid,public.payment_method,uuid)','EXECUTE'), 'anon cannot execute cash-aware expense RPC');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='expenses' AND column_name='cash_session_id'), 'ordinary expenses reuse the existing cash session column');
SELECT ok(EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND tablename='expenses' AND indexname='expenses_cash_session_reconciliation_idx'), 'cash expense reconciliation index exists');
SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.get_cash_session_expected(uuid)'::regprocedure), '%sum(e.amount)%', 'cash preview subtracts ordinary cash expenses');
SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.close_cash_session(uuid,numeric)'::regprocedure), '%sum(e.amount)%', 'cash close subtracts ordinary cash expenses');

SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.mark_payroll_paid(uuid,uuid,payment_method,uuid,text)'::regprocedure), '%FROM public.cash_sessions cs%', 'cash payroll validates its session against the tenant and branch');
SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.mark_payroll_paid(uuid,uuid,payment_method,uuid,text)'::regprocedure), '%FOR UPDATE%', 'cash payroll locks the session before recording its disbursement');

SELECT alike((SELECT prosrc FROM pg_proc WHERE oid='private.mark_payroll_paid(uuid,uuid,payment_method,uuid,text)'::regprocedure), '%cashier_id IS DISTINCT FROM v_actor%', 'cash payroll fails closed when the session cashier is not the authenticated actor');

SELECT * FROM finish();
ROLLBACK;

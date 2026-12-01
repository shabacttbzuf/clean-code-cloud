BEGIN;
SELECT plan(22);

SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='payroll_runs' AND column_name='paid_by' AND data_type='uuid'), 'payroll runs record the authenticated payment actor');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='payroll_runs' AND column_name='payment_method' AND udt_name='payment_method'), 'payroll runs record the payment method');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='payroll_runs' AND column_name='payment_reference'), 'payroll runs record non-cash payment references');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='payroll_runs' AND column_name='cash_session_id'), 'cash payroll disbursements are tied to a cash session');

SELECT ok(EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.payroll_runs'::regclass AND conname='payroll_runs_payment_method_check'), 'only cash, card and transfer are valid payroll disbursement methods');
SELECT ok(EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.payroll_runs'::regclass AND conname='payroll_runs_cash_session_scope_fkey'), 'cash session foreign key binds the payment to the same tenant and branch');

SELECT ok(to_regprocedure('private.guard_payroll_paid_transition()') IS NOT NULL, 'payroll paid transition guard exists');
SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='public.payroll_runs'::regclass AND tgname='payroll_runs_guard_paid_transition' AND NOT tgisinternal), 'payroll paid transition guard is installed');
SELECT ok(to_regprocedure('private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)') IS NOT NULL, 'private payroll payment worker exists');
SELECT ok(to_regprocedure('public.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)') IS NOT NULL, 'authenticated payroll payment RPC exists');

SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)'::regprocedure), true, 'private payroll payment worker is SECURITY DEFINER');
SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='public.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)'::regprocedure), false, 'public payroll payment wrapper is SECURITY INVOKER');
SELECT like((SELECT proconfig::text FROM pg_proc WHERE oid='public.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)'::regprocedure), '%search_path=pg_catalog, public, private, auth, pg_temp%', 'public payroll payment wrapper pins a safe search_path');

SELECT ok(has_function_privilege('authenticated','public.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)','EXECUTE'), 'authenticated users can call payroll payment RPC');
SELECT ok(NOT has_function_privilege('anon','public.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)','EXECUTE'), 'anon cannot call payroll payment RPC');

SELECT like((SELECT prosrc FROM pg_proc WHERE oid='private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)'::regprocedure), '%FOR UPDATE%', 'payroll payment serializes concurrent requests by locking the payroll run');
SELECT like((SELECT prosrc FROM pg_proc WHERE oid='private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)'::regprocedure), '%already been paid with different payment details%', 'a retry with changed payment details is rejected');
SELECT like((SELECT prosrc FROM pg_proc WHERE oid='private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)'::regprocedure), '%can_access_payroll_run_record%', 'payroll payment enforces tenant and branch scope');

SELECT like((SELECT prosrc FROM pg_proc WHERE oid='private.guard_payroll_paid_transition()'::regprocedure), '%v_session.status <> ''open''%', 'cash payroll payments require an open cash session');
SELECT like((SELECT prosrc FROM pg_proc WHERE oid='private.guard_payroll_paid_transition()'::regprocedure), '%OLD.status = ''paid''%', 'paid payroll payment details cannot be rewritten');
SELECT like((SELECT prosrc FROM pg_proc WHERE oid='private.close_cash_session(uuid,numeric)'::regprocedure), '%FROM public.payroll_runs pr%', 'cash-session close includes payroll cash disbursements');
SELECT like((SELECT prosrc FROM pg_proc WHERE oid='private.close_cash_session(uuid,numeric)'::regprocedure), '%pr.payment_method = ''cash''%', 'only cash payroll disbursements reduce expected cash');

SELECT * FROM finish();
ROLLBACK;

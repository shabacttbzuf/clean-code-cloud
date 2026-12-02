BEGIN;
SELECT plan(40);

SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='payroll_runs' AND column_name='paid_by' AND data_type='uuid'), 'payroll runs record the authenticated payment actor');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='payroll_runs' AND column_name='payment_method' AND udt_name='payment_method'), 'payroll runs record the payment method');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='payroll_runs' AND column_name='payment_reference'), 'payroll runs record non-cash payment references');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='payroll_runs' AND column_name='cash_session_id'), 'cash payroll disbursements are tied to a cash session');

SELECT ok(EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.payroll_runs'::regclass AND conname='payroll_runs_payment_method_check'), 'only cash, card and transfer are valid payroll disbursement methods');
SELECT ok(EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.payroll_runs'::regclass AND conname='payroll_runs_cash_session_scope_fkey'), 'cash session foreign key binds the payment to the same tenant and branch');

SELECT ok(to_regprocedure('private.assert_payroll_run_reconciled(uuid,uuid)') IS NOT NULL, 'shared payroll reconciliation guard exists');
SELECT ok((SELECT prosrc LIKE '%Payroll cannot be paid without employee item snapshots%' FROM pg_proc WHERE oid='private.assert_payroll_run_reconciled(uuid,uuid)'::regprocedure), 'empty payroll runs cannot be paid');
SELECT ok((SELECT prosrc LIKE '%Payroll totals must reconcile with employee snapshots before payment%' FROM pg_proc WHERE oid='private.assert_payroll_run_reconciled(uuid,uuid)'::regprocedure), 'payment requires totals to match employee snapshots');
SELECT ok(to_regprocedure('private.guard_payroll_paid_transition()') IS NOT NULL, 'payroll paid transition guard exists');
SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='public.payroll_runs'::regclass AND tgname='payroll_runs_guard_paid_transition' AND NOT tgisinternal), 'payroll paid transition guard is installed');
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='expenses' AND column_name='payroll_run_id'), 'payroll disbursements create a linked expense row');
SELECT ok(EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.expenses'::regclass AND conname='expenses_payroll_run_tenant_fkey'), 'payroll expense link is constrained to the same tenant');
SELECT ok(EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.expenses'::regclass AND conname='expenses_cash_session_scope_fkey'), 'payroll expense cash session is constrained to the same tenant and branch');
SELECT ok(EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.expenses'::regclass AND conname='expenses_payroll_payment_details_check'), 'payroll expense payment details must match the payment method');
SELECT ok(EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.expenses'::regclass AND conname='expenses_payment_reference_length'), 'payroll expense payment references are length limited');
SELECT ok(EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND tablename='expenses' AND indexname='expenses_tenant_payroll_run_unique'), 'one expense per payroll run is enforced');
SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='public.expenses'::regclass AND tgname='expenses_zz_guard_payroll_history' AND NOT tgisinternal), 'payroll expense records are immutable');
SELECT ok((SELECT prosrc LIKE '%INSERT INTO public.expenses%' AND prosrc LIKE '%الرواتب والأجور%' FROM pg_proc WHERE oid='private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)'::regprocedure), 'payroll payment atomically records the payroll expense');
SELECT ok(to_regprocedure('private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)') IS NOT NULL, 'private payroll payment worker exists');
SELECT ok(to_regprocedure('public.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)') IS NOT NULL, 'authenticated payroll payment RPC exists');

SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)'::regprocedure), true, 'private payroll payment worker is SECURITY DEFINER');
SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='public.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)'::regprocedure), false, 'public payroll payment wrapper is SECURITY INVOKER');
SELECT ok((SELECT array_to_string(proconfig, ',') LIKE '%search_path=pg_catalog, public, private, auth, pg_temp%' FROM pg_proc WHERE oid='public.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)'::regprocedure), 'public payroll payment wrapper pins a safe search_path');

SELECT ok(has_function_privilege('authenticated','public.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)','EXECUTE'), 'authenticated users can call payroll payment RPC');
SELECT ok(NOT has_function_privilege('anon','public.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)','EXECUTE'), 'anon cannot call payroll payment RPC');

SELECT ok((SELECT prosrc LIKE '%FOR UPDATE%' FROM pg_proc WHERE oid='private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)'::regprocedure), 'payroll payment serializes concurrent requests by locking the payroll run');
SELECT ok((SELECT prosrc LIKE '%already been paid with different payment details%' FROM pg_proc WHERE oid='private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)'::regprocedure), 'a retry with changed payment details is rejected');
SELECT ok((SELECT prosrc NOT LIKE '%v_run.paid_by = v_actor%' FROM pg_proc WHERE oid='private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)'::regprocedure), 'identical authorized retries are idempotent across payment actors');
SELECT ok((SELECT prosrc LIKE '%can_access_payroll_run_record%' FROM pg_proc WHERE oid='private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)'::regprocedure), 'payroll payment enforces tenant and branch scope');

SELECT ok((SELECT prosrc LIKE '%private.assert_payroll_run_reconciled(NEW.tenant_id, NEW.id)%' FROM pg_proc WHERE oid='private.guard_payroll_paid_transition()'::regprocedure), 'direct paid transitions require reconciled item snapshots');
SELECT ok((SELECT prosrc LIKE '%private.assert_payroll_run_reconciled(_tenant_id, _run_id)%' FROM pg_proc WHERE oid='private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)'::regprocedure), 'payroll payment RPC requires reconciled item snapshots');
SELECT ok((SELECT prosrc LIKE '%v_session.status <> ''open''%' FROM pg_proc WHERE oid='private.guard_payroll_paid_transition()'::regprocedure), 'cash payroll payments require an open cash session');
SELECT ok((SELECT position('public.has_permission(auth.uid(), NEW.tenant_id, ''payroll.approve'')' in prosrc) > 0 FROM pg_proc WHERE oid='private.guard_payroll_paid_transition()'::regprocedure), 'direct payroll paid updates still require payroll.approve');
SELECT ok((SELECT prosrc LIKE '%OLD.status = ''paid''%' FROM pg_proc WHERE oid='private.guard_payroll_paid_transition()'::regprocedure), 'paid payroll payment details cannot be rewritten');
SELECT ok((SELECT prosrc LIKE '%FROM public.payroll_runs pr%' FROM pg_proc WHERE oid='private.close_cash_session(uuid,numeric)'::regprocedure), 'cash-session close includes payroll cash disbursements');
SELECT ok((SELECT position('+ coalesce((SELECT sum(cp.amount)' in prosrc) > 0 FROM pg_proc WHERE oid='private.close_cash_session(uuid,numeric)'::regprocedure), 'cash customer collections increase expected cash');
SELECT ok((SELECT position('- coalesce((SELECT sum(sp.amount)' in prosrc) > 0 FROM pg_proc WHERE oid='private.close_cash_session(uuid,numeric)'::regprocedure), 'cash supplier payments reduce expected cash');
SELECT ok((SELECT prosrc LIKE '%pr.payment_method = ''cash''%' FROM pg_proc WHERE oid='private.close_cash_session(uuid,numeric)'::regprocedure), 'only cash payroll disbursements reduce expected cash');

SELECT ok((SELECT prosrc LIKE '%pi.gross < 0 OR pi.net < 0%' FROM pg_proc WHERE oid='private.assert_payroll_run_reconciled(uuid,uuid)'::regprocedure), 'negative payroll snapshots cannot be paid');

SELECT * FROM finish();
ROLLBACK;

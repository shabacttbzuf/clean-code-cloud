BEGIN;
SELECT plan(18);

SELECT ok(to_regprocedure('private.guard_payroll_financial_history()') IS NOT NULL, 'payroll financial-history guard exists');
SELECT is((SELECT prosecdef FROM pg_proc WHERE oid='private.guard_payroll_financial_history()'::regprocedure), true, 'payroll financial-history guard is SECURITY DEFINER');
SELECT ok((SELECT array_to_string(proconfig, ',') LIKE '%search_path=pg_catalog, public, private, auth, pg_temp%' FROM pg_proc WHERE oid='private.guard_payroll_financial_history()'::regprocedure), 'payroll guard pins its search_path');
SELECT ok(NOT has_function_privilege('anon','private.guard_payroll_financial_history()','EXECUTE'), 'anon cannot execute the private trigger function');
SELECT ok(NOT has_function_privilege('authenticated','private.guard_payroll_financial_history()','EXECUTE'), 'authenticated cannot execute the private trigger function');

SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='public.payroll_runs'::regclass AND tgname='payroll_runs_zz_guard_financial_history' AND NOT tgisinternal), 'payroll runs have a permanent-history guard');
SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='public.payroll_items'::regclass AND tgname='payroll_items_zz_guard_financial_history' AND NOT tgisinternal), 'payroll items have a snapshot immutability guard');
SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='public.bonuses'::regclass AND tgname='bonuses_zz_guard_payroll_linked_history' AND NOT tgisinternal), 'linked bonuses have an immutability guard');
SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='public.deductions'::regclass AND tgname='deductions_zz_guard_payroll_linked_history' AND NOT tgisinternal), 'linked deductions have an immutability guard');

SELECT ok((SELECT prosrc LIKE '%OLD.status = ''draft'' AND NEW.status = ''approved''%' FROM pg_proc WHERE oid='private.guard_payroll_financial_history()'::regprocedure), 'draft payroll approval is validated before the status transition');
SELECT ok((SELECT prosrc LIKE '%Payroll cannot be approved without employee item snapshots%' FROM pg_proc WHERE oid='private.guard_payroll_financial_history()'::regprocedure), 'empty payroll runs cannot be approved');
SELECT ok((SELECT prosrc LIKE '%Payroll totals must match employee item snapshots before approval%' FROM pg_proc WHERE oid='private.guard_payroll_financial_history()'::regprocedure), 'payroll totals must reconcile with item snapshots');
SELECT ok((SELECT prosrc LIKE '%OLD.status IN (''paid'', ''rejected'')%' FROM pg_proc WHERE oid='private.guard_payroll_financial_history()'::regprocedure), 'paid and rejected payroll runs cannot be changed');
SELECT ok((SELECT prosrc LIKE '%Payroll item snapshots cannot be deleted%' FROM pg_proc WHERE oid='private.guard_payroll_financial_history()'::regprocedure), 'payroll item snapshots cannot be deleted');
SELECT ok((SELECT prosrc LIKE '%auth.role() IS DISTINCT FROM ''service_role''%' FROM pg_proc WHERE oid='private.guard_payroll_financial_history()'::regprocedure), 'only the trusted service-role rejection flow can backfill item snapshots');
SELECT ok((SELECT prosrc LIKE '%NEW.payroll_item_id IS NULL%' AND prosrc LIKE '%auth.role() = ''service_role''%' FROM pg_proc WHERE oid='private.guard_payroll_financial_history()'::regprocedure), 'only service-role rejection can unlink source compensation rows');
SELECT ok((SELECT prosrc LIKE '%to_jsonb(NEW) - ARRAY[''payroll_item_id'', ''updated_at'']%' FROM pg_proc WHERE oid='private.guard_payroll_financial_history()'::regprocedure), 'rejection unlink cannot modify bonus or deduction source values');

SELECT ok((SELECT prosrc LIKE '%pi.gross < 0 OR pi.net < 0%' FROM pg_proc WHERE oid='private.guard_payroll_financial_history()'::regprocedure), 'negative payroll items cannot be approved');

SELECT * FROM finish();
ROLLBACK;

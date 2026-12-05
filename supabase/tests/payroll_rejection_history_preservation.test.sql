BEGIN;
SELECT plan(8);

SELECT ok(
  EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='payroll_items'
      AND column_name='bonus_details' AND data_type='jsonb'
  ),
  'payroll items store immutable bonus detail snapshots'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='payroll_items'
      AND column_name='deduction_details' AND data_type='jsonb'
  ),
  'payroll items store immutable deduction detail snapshots'
);

SELECT ok(
  (SELECT prosrc NOT LIKE '%DELETE FROM public.payroll_items%'
   FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  'rejecting a run does not delete its payroll item history'
);

SELECT ok(
  (SELECT prosrc NOT LIKE '%total_gross = 0%'
          AND prosrc NOT LIKE '%total_net = 0%'
          AND prosrc NOT LIKE '%total_bonuses = 0%'
          AND prosrc NOT LIKE '%total_deductions = 0%'
   FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  'rejecting a run does not erase its calculated financial totals'
);

SELECT ok(
  (SELECT position('SET payroll_item_id = NULL' in prosrc) > 0
   FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  'source bonuses and deductions are released for a corrected rerun'
);

SELECT ok(
  (SELECT position('bonus_details' in prosrc) > 0
   FROM pg_proc WHERE oid='private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'atomic payroll generation snapshots bonus details on each item'
);

SELECT ok(
  (SELECT position('deduction_details' in prosrc) > 0
   FROM pg_proc WHERE oid='private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'atomic payroll generation snapshots deduction details on each item'
);

SELECT ok(
  (SELECT position('applied_date' in prosrc) > 0 AND position('reason' in prosrc) > 0
   FROM pg_proc WHERE oid='private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'adjustment snapshots retain their source reason and applied date'
);

SELECT * FROM finish();
ROLLBACK;

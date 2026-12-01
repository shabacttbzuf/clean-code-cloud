BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(19);

-- Synthetic tenant, employee and payroll records. Everything is rolled back.
INSERT INTO auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) VALUES (
  '00000000-0000-0000-0000-000000000501',
  'authenticated','authenticated','payroll-history-guard@example.invalid','',now(),
  '{"provider":"email","providers":["email"]}'::jsonb,'{}'::jsonb,now(),now()
);

SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000501',true);
SELECT set_config('request.jwt.claim.role','authenticated',true);

INSERT INTO public.tenants(id,name,owner_id)
VALUES ('00000000-0000-0000-0000-000000000511','Payroll history guard fixture','00000000-0000-0000-0000-000000000501');

INSERT INTO public.user_roles(user_id,tenant_id,role,company_id,branch_id)
VALUES ('00000000-0000-0000-0000-000000000501','00000000-0000-0000-0000-000000000511','owner',NULL,NULL);

INSERT INTO public.employees(id,tenant_id,full_name,base_salary)
VALUES ('00000000-0000-0000-0000-000000000521','00000000-0000-0000-0000-000000000511','Payroll Guard Employee',1000);

INSERT INTO public.payroll_runs(id,tenant_id,period_month,period_year,status,created_by,total_net)
VALUES ('00000000-0000-0000-0000-000000000531','00000000-0000-0000-0000-000000000511',12,2098,'draft','00000000-0000-0000-0000-000000000501',100);

INSERT INTO public.payroll_items(id,tenant_id,payroll_run_id,employee_id,net)
VALUES ('00000000-0000-0000-0000-000000000541','00000000-0000-0000-0000-000000000511','00000000-0000-0000-0000-000000000531','00000000-0000-0000-0000-000000000521',100);

INSERT INTO public.bonuses(id,tenant_id,employee_id,amount,reason,bonus_type,applied_date,payroll_item_id,created_by)
VALUES ('00000000-0000-0000-0000-000000000551','00000000-0000-0000-0000-000000000511','00000000-0000-0000-0000-000000000521',10,'fixture bonus','other',CURRENT_DATE,'00000000-0000-0000-0000-000000000541','00000000-0000-0000-0000-000000000501');

INSERT INTO public.deductions(id,tenant_id,employee_id,amount,reason,deduction_type,applied_date,payroll_item_id,created_by)
VALUES ('00000000-0000-0000-0000-000000000561','00000000-0000-0000-0000-000000000511','00000000-0000-0000-0000-000000000521',5,'fixture deduction','other',CURRENT_DATE,'00000000-0000-0000-0000-000000000541','00000000-0000-0000-0000-000000000501');

SELECT lives_ok(
  $$UPDATE public.payroll_runs SET total_net=101 WHERE id='00000000-0000-0000-0000-000000000531'$$,
  'draft payroll totals remain writable for atomic payroll generation'
);

SELECT throws_ok(
  $$UPDATE public.payroll_items SET net=101 WHERE id='00000000-0000-0000-0000-000000000541'$$,
  '55000', NULL,
  'authenticated users cannot rewrite generated payroll item snapshots'
);

SELECT throws_ok(
  $$UPDATE public.bonuses SET amount=99 WHERE id='00000000-0000-0000-0000-000000000551'$$,
  '55000', NULL,
  'linked bonus source values cannot be changed'
);

SELECT throws_ok(
  $$DELETE FROM public.deductions WHERE id='00000000-0000-0000-0000-000000000561'$$,
  '55000', NULL,
  'linked deduction source rows cannot be deleted'
);

SELECT set_config('request.jwt.claim.role','service_role',true);
SELECT lives_ok(
  $$SELECT public.reject_payroll_run(
    '00000000-0000-0000-0000-000000000531',
    '00000000-0000-0000-0000-000000000511',
    'fixture rejection for immutability regression',
    '00000000-0000-0000-0000-000000000501'
  )$$,
  'trusted rejection can backfill item snapshots and release source rows atomically'
);

SELECT set_config('request.jwt.claim.role','authenticated',true);

SELECT is(
  (SELECT status FROM public.payroll_runs WHERE id='00000000-0000-0000-0000-000000000531'),
  'rejected',
  'rejection state is persisted'
);

SELECT ok(
  (SELECT bonus_details @> jsonb_build_array(jsonb_build_object('id','00000000-0000-0000-0000-000000000551','amount',10,'reason','fixture bonus'))
   FROM public.payroll_items WHERE id='00000000-0000-0000-0000-000000000541'),
  'bonus amount and reason remain in the rejected payroll item snapshot'
);

SELECT ok(
  (SELECT deduction_details @> jsonb_build_array(jsonb_build_object('id','00000000-0000-0000-0000-000000000561','amount',5,'reason','fixture deduction'))
   FROM public.payroll_items WHERE id='00000000-0000-0000-0000-000000000541'),
  'deduction amount and reason remain in the rejected payroll item snapshot'
);

SELECT is(
  (SELECT payroll_item_id FROM public.bonuses WHERE id='00000000-0000-0000-0000-000000000551'),
  NULL::uuid,
  'rejection releases the bonus source row for a corrected rerun'
);

SELECT is(
  (SELECT payroll_item_id FROM public.deductions WHERE id='00000000-0000-0000-0000-000000000561'),
  NULL::uuid,
  'rejection releases the deduction source row for a corrected rerun'
);

SELECT is(
  (SELECT amount FROM public.bonuses WHERE id='00000000-0000-0000-0000-000000000551'),
  10::numeric,
  'rejection does not alter the original bonus amount'
);

SELECT is(
  (SELECT amount FROM public.deductions WHERE id='00000000-0000-0000-0000-000000000561'),
  5::numeric,
  'rejection does not alter the original deduction amount'
);

SELECT throws_ok(
  $$UPDATE public.payroll_runs SET total_net=1 WHERE id='00000000-0000-0000-0000-000000000531'$$,
  '55000', NULL,
  'rejected payroll totals cannot be rewritten'
);

SELECT throws_ok(
  $$DELETE FROM public.payroll_runs WHERE id='00000000-0000-0000-0000-000000000531'$$,
  '55000', NULL,
  'payroll runs cannot be deleted'
);

SELECT throws_ok(
  $$UPDATE public.payroll_items SET net=1 WHERE id='00000000-0000-0000-0000-000000000541'$$,
  '55000', NULL,
  'rejected payroll item snapshots cannot be rewritten'
);

SELECT throws_ok(
  $$DELETE FROM public.payroll_items WHERE id='00000000-0000-0000-0000-000000000541'$$,
  '55000', NULL,
  'payroll item snapshots cannot be deleted'
);

SELECT lives_ok(
  $$UPDATE public.bonuses SET amount=11 WHERE id='00000000-0000-0000-0000-000000000551'$$,
  'released bonus can be corrected after rejection'
);

SELECT lives_ok(
  $$UPDATE public.deductions SET amount=6 WHERE id='00000000-0000-0000-0000-000000000561'$$,
  'released deduction can be corrected after rejection'
);

SELECT is(
  (SELECT total_net FROM public.payroll_runs WHERE id='00000000-0000-0000-0000-000000000531'),
  101::numeric,
  'rejected run retains its original calculated total'
);

SELECT * FROM finish();
ROLLBACK;

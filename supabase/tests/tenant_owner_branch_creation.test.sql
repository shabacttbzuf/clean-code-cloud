begin;
create extension if not exists pgtap with schema extensions;
select plan(4);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('00000000-0000-0000-0000-000000000301','authenticated','authenticated','mo-tenant-owner@example.invalid','',now(),'{}','{}',now(),now()),
  ('00000000-0000-0000-0000-000000000302','authenticated','authenticated','mo-company-manager@example.invalid','',now(),'{}','{}',now(),now());

insert into public.tenants(id, name, owner_id)
values ('00000000-0000-0000-0000-000000000311','Mo branch trigger regression','00000000-0000-0000-0000-000000000301');

insert into public.companies(id, tenant_id, name)
values
  ('00000000-0000-0000-0000-000000000321','00000000-0000-0000-0000-000000000311','Owner company'),
  ('00000000-0000-0000-0000-000000000322','00000000-0000-0000-0000-000000000311','Other company');

insert into public.user_roles(user_id, tenant_id, role, company_id, branch_id)
values
  ('00000000-0000-0000-0000-000000000301','00000000-0000-0000-0000-000000000311','owner',null,null),
  ('00000000-0000-0000-0000-000000000302','00000000-0000-0000-0000-000000000311','manager','00000000-0000-0000-0000-000000000321',null);

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000301',true);
set local role authenticated;

select lives_ok(
  'insert into public.branches(id,tenant_id,company_id,name)
    values (''00000000-0000-0000-0000-000000000331'',''00000000-0000-0000-0000-000000000311'',''00000000-0000-0000-0000-000000000321'',''Owner-created branch'')',
  'Tenant owner can create a branch under a company in their own tenant'
);

select is(
  (select count(*)::integer from public.branches where id='00000000-0000-0000-0000-000000000331'),
  1,
  'Tenant-owner branch insert persists exactly one branch'
);

select lives_ok(
  $insert$insert into public.branches(id,tenant_id,company_id,name)
    values ('00000000-0000-0000-0000-000000000333','00000000-0000-0000-0000-000000000311','00000000-0000-0000-0000-000000000322','Owner branch in second company')$insert$,
  'Tenant owner can create a branch in another company within the same tenant'
);

reset role;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000302',true);
set local role authenticated;

select throws_ok(
  'insert into public.branches(id,tenant_id,company_id,name)
    values (''00000000-0000-0000-0000-000000000332'',''00000000-0000-0000-0000-000000000311'',''00000000-0000-0000-0000-000000000322'',''Out-of-company branch'')',
  '42501', null,
  'Company manager cannot create a branch outside their assigned company'
);

reset role;
select * from finish();
rollback;

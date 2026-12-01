begin;
create extension if not exists pgtap with schema extensions;
select plan(13);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('00000000-0000-0000-0000-000000000301','authenticated','authenticated','mo-tenant-owner@example.invalid','',now(),'{}','{}',now(),now()),
  ('00000000-0000-0000-0000-000000000302','authenticated','authenticated','mo-company-manager@example.invalid','',now(),'{}','{}',now(),now()),
  ('00000000-0000-0000-0000-000000000303','authenticated','authenticated','mo-branch-owner@example.invalid','',now(),'{}','{}',now(),now()),
  ('00000000-0000-0000-0000-000000000304','authenticated','authenticated','mo-branch-manager@example.invalid','',now(),'{}','{}',now(),now());

insert into public.tenants(id, name, owner_id)
values ('00000000-0000-0000-0000-000000000311','Mo branch trigger regression','00000000-0000-0000-0000-000000000301');

insert into public.companies(id, tenant_id, name)
values
  ('00000000-0000-0000-0000-000000000321','00000000-0000-0000-0000-000000000311','Owner company'),
  ('00000000-0000-0000-0000-000000000322','00000000-0000-0000-0000-000000000311','Other company');

-- The branch trigger validates the actor's tenant-wide owner membership
-- even while fixtures are inserted by the migration-test database role.
update public.profiles
set tenant_id='00000000-0000-0000-0000-000000000311',
    company_id='00000000-0000-0000-0000-000000000321',
    branch_id=null
where id='00000000-0000-0000-0000-000000000301';

update public.profiles
set tenant_id='00000000-0000-0000-0000-000000000311',
    company_id='00000000-0000-0000-0000-000000000321',
    branch_id='00000000-0000-0000-0000-000000000330'
where id='00000000-0000-0000-0000-000000000304';

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000301',true);

insert into public.user_roles(user_id, tenant_id, role, company_id, branch_id)
values ('00000000-0000-0000-0000-000000000301','00000000-0000-0000-0000-000000000311','owner',null,null);

insert into public.branches(id,tenant_id,company_id,name)
values ('00000000-0000-0000-0000-000000000330','00000000-0000-0000-0000-000000000311','00000000-0000-0000-0000-000000000321','Existing scoped branch');

insert into public.user_roles(user_id, tenant_id, role, company_id, branch_id)
values
  ('00000000-0000-0000-0000-000000000302','00000000-0000-0000-0000-000000000311','manager','00000000-0000-0000-0000-000000000321',null),
  ('00000000-0000-0000-0000-000000000303','00000000-0000-0000-0000-000000000311','owner',null,'00000000-0000-0000-0000-000000000330'),
  ('00000000-0000-0000-0000-000000000304','00000000-0000-0000-0000-000000000311','manager','00000000-0000-0000-0000-000000000321','00000000-0000-0000-0000-000000000330');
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
  'insert into public.branches(id,tenant_id,company_id,name)
    values (''00000000-0000-0000-0000-000000000333'',''00000000-0000-0000-0000-000000000311'',''00000000-0000-0000-0000-000000000322'',''Owner branch in second company'')',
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
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000303',true);
set local role authenticated;

select is(
  private.is_tenant_owner_user(auth.uid(),'00000000-0000-0000-0000-000000000311'),
  false,
  'a branch-scoped owner is not treated as a tenant-wide owner'
);

select throws_ok(
  'insert into public.branches(id,tenant_id,company_id,name) values (''00000000-0000-0000-0000-000000000334'',''00000000-0000-0000-0000-000000000311'',''00000000-0000-0000-0000-000000000322'',''Branch-scoped owner cannot cross company'')',
  '42501', null,
  'Branch-scoped owner cannot create a branch in another company'
);

select is(
  private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000311','00000000-0000-0000-0000-000000000330'),
  true,
  'branch-scoped owner can access their assigned branch'
);

select is(
  private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000311','00000000-0000-0000-0000-000000000333'),
  false,
  'branch-scoped owner cannot access another company branch'
);

select is(
  private.can_access_creator_company('00000000-0000-0000-0000-000000000311',auth.uid()),
  false,
  'branch-scoped owner is not granted tenant-wide creator-company access'
);

reset role;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000304',true);
set local role authenticated;

select is(
  private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000311','00000000-0000-0000-0000-000000000330'),
  true,
  'branch manager can access the assigned branch'
);

select is(
  private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000311','00000000-0000-0000-0000-000000000331'),
  false,
  'branch manager cannot access another branch in the same company'
);

select is(
  private.can_access_creator_company('00000000-0000-0000-0000-000000000311','00000000-0000-0000-0000-000000000301'),
  false,
  'branch manager cannot access branchless company-level creator records'
);

select is(
  private.can_access_creator_company('00000000-0000-0000-0000-000000000311',auth.uid()),
  true,
  'branch manager retains access to records created within their own branch'
);

reset role;
select * from finish();
rollback;

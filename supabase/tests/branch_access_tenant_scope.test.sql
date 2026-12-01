BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(13);

INSERT INTO auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) VALUES
  ('00000000-0000-0000-0000-000000000401','authenticated','authenticated','branch-scope-tenant-owner@example.invalid','',now(),'{}','{}',now(),now()),
  ('00000000-0000-0000-0000-000000000402','authenticated','authenticated','branch-scope-company-manager-one@example.invalid','',now(),'{}','{}',now(),now()),
  ('00000000-0000-0000-0000-000000000403','authenticated','authenticated','branch-scope-company-manager-two@example.invalid','',now(),'{}','{}',now(),now()),
  ('00000000-0000-0000-0000-000000000404','authenticated','authenticated','branch-scope-tenant-two-owner@example.invalid','',now(),'{}','{}',now(),now()),
  ('00000000-0000-0000-0000-000000000405','authenticated','authenticated','branch-scope-super-owner@example.invalid','',now(),'{}','{}',now(),now()),
  ('00000000-0000-0000-0000-000000000406','authenticated','authenticated','branch-scope-branch-owner@example.invalid','',now(),'{}','{}',now(),now()),
  ('00000000-0000-0000-0000-000000000407','authenticated','authenticated','branch-scope-branch-manager@example.invalid','',now(),'{}','{}',now(),now());

INSERT INTO public.super_owners(user_id) VALUES ('00000000-0000-0000-0000-000000000405');

INSERT INTO public.tenants(id, name, owner_id) VALUES
  ('00000000-0000-0000-0000-000000000411','Branch scope tenant one','00000000-0000-0000-0000-000000000401'),
  ('00000000-0000-0000-0000-000000000412','Branch scope tenant two','00000000-0000-0000-0000-000000000404');

INSERT INTO public.companies(id, tenant_id, name) VALUES
  ('00000000-0000-0000-0000-000000000421','00000000-0000-0000-0000-000000000411','Branch scope company one'),
  ('00000000-0000-0000-0000-000000000422','00000000-0000-0000-0000-000000000412','Branch scope company two');

UPDATE public.profiles SET tenant_id='00000000-0000-0000-0000-000000000411', company_id=NULL, branch_id=NULL
WHERE id='00000000-0000-0000-0000-000000000401';
UPDATE public.profiles SET tenant_id='00000000-0000-0000-0000-000000000411', company_id='00000000-0000-0000-0000-000000000421', branch_id=NULL
WHERE id='00000000-0000-0000-0000-000000000402';
UPDATE public.profiles SET tenant_id='00000000-0000-0000-0000-000000000412', company_id='00000000-0000-0000-0000-000000000422', branch_id=NULL
WHERE id='00000000-0000-0000-0000-000000000403';
UPDATE public.profiles SET tenant_id='00000000-0000-0000-0000-000000000412', company_id=NULL, branch_id=NULL
WHERE id='00000000-0000-0000-0000-000000000404';
UPDATE public.profiles SET tenant_id='00000000-0000-0000-0000-000000000411', company_id=NULL, branch_id='00000000-0000-0000-0000-000000000431'
WHERE id='00000000-0000-0000-0000-000000000406';
UPDATE public.profiles SET tenant_id='00000000-0000-0000-0000-000000000411', company_id='00000000-0000-0000-0000-000000000421', branch_id='00000000-0000-0000-0000-000000000431'
WHERE id='00000000-0000-0000-0000-000000000407';

INSERT INTO public.user_roles(user_id, tenant_id, role, company_id, branch_id) VALUES
  ('00000000-0000-0000-0000-000000000401','00000000-0000-0000-0000-000000000411','owner',NULL,NULL),
  ('00000000-0000-0000-0000-000000000402','00000000-0000-0000-0000-000000000411','manager','00000000-0000-0000-0000-000000000421',NULL),
  ('00000000-0000-0000-0000-000000000403','00000000-0000-0000-0000-000000000412','manager','00000000-0000-0000-0000-000000000422',NULL),
  ('00000000-0000-0000-0000-000000000404','00000000-0000-0000-0000-000000000412','owner',NULL,NULL);

SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000402',true);
INSERT INTO public.branches(id,tenant_id,company_id,name)
VALUES ('00000000-0000-0000-0000-000000000431','00000000-0000-0000-0000-000000000411','00000000-0000-0000-0000-000000000421','Branch in tenant one');

INSERT INTO public.user_roles(user_id, tenant_id, role, company_id, branch_id) VALUES
  ('00000000-0000-0000-0000-000000000406','00000000-0000-0000-0000-000000000411','owner',NULL,'00000000-0000-0000-0000-000000000431'),
  ('00000000-0000-0000-0000-000000000407','00000000-0000-0000-0000-000000000411','manager','00000000-0000-0000-0000-000000000421','00000000-0000-0000-0000-000000000431');
INSERT INTO public.branches(id,tenant_id,company_id,name)
VALUES ('00000000-0000-0000-0000-000000000433','00000000-0000-0000-0000-000000000411','00000000-0000-0000-0000-000000000421','Second branch in tenant one');

SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000403',true);
INSERT INTO public.branches(id,tenant_id,company_id,name)
VALUES ('00000000-0000-0000-0000-000000000432','00000000-0000-0000-0000-000000000412','00000000-0000-0000-0000-000000000422','Branch in tenant two');

SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000401',true);
SET LOCAL ROLE authenticated;

SELECT is(private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000411','00000000-0000-0000-0000-000000000431'), true, 'tenant owner can access a branch in their own tenant');
SELECT is(private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000411','00000000-0000-0000-0000-000000000432'), false, 'tenant owner cannot use a branch id from another tenant');
SELECT is(private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000412','00000000-0000-0000-0000-000000000432'), false, 'tenant owner cannot access another tenant without membership');
SELECT is(private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000411',NULL), true, 'tenant owner retains access to branchless tenant-level records');
SELECT is(private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000411','00000000-0000-0000-0000-000000000499'), false, 'nonexistent branch fails closed');
SELECT is(private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000412',NULL), false, 'branchless scope remains tenant-bound');

SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000405',true);
SELECT is(private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000411','00000000-0000-0000-0000-000000000431'), true, 'Super Owner can access a real branch in the requested tenant');
SELECT is(private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000411','00000000-0000-0000-0000-000000000432'), false, 'Super Owner cannot pair a branch id with the wrong tenant id');


SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000406',true);
SELECT is(private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000411','00000000-0000-0000-0000-000000000431'), true, 'branch-scoped owner can access their assigned branch');
SELECT is(private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000411','00000000-0000-0000-0000-000000000433'), false, 'branch-scoped owner cannot access another branch in the same tenant');
SELECT is(private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000411',NULL), false, 'branch-scoped owner cannot access branchless tenant-wide records');

SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000407',true);
SELECT is(private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000411','00000000-0000-0000-0000-000000000431'), true, 'branch-scoped company manager can access their assigned branch');
SELECT is(private.can_access_branch(auth.uid(),'00000000-0000-0000-0000-000000000411','00000000-0000-0000-0000-000000000433'), false, 'branch-scoped company manager cannot access sibling branch');

SELECT * FROM finish();
ROLLBACK;

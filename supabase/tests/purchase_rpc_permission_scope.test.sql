BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(9);

-- Isolated fixtures: one tenant, one company/branch, two cashier actors with
-- deliberately distinct action-level permissions, and one tenant owner.
INSERT INTO auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) VALUES
  ('20000000-0000-4000-8000-000000000001','authenticated','authenticated','purchase-rpc-owner@example.invalid','',now(),'{}','{}',now(),now()),
  ('20000000-0000-4000-8000-000000000002','authenticated','authenticated','purchase-rpc-receiver@example.invalid','',now(),'{}','{}',now(),now()),
  ('20000000-0000-4000-8000-000000000003','authenticated','authenticated','purchase-rpc-returner@example.invalid','',now(),'{}','{}',now(),now());

INSERT INTO public.tenants (id, name, owner_id)
VALUES ('10000000-0000-4000-8000-000000000001','Purchase RPC regression tenant','20000000-0000-4000-8000-000000000001');

INSERT INTO public.companies (id, tenant_id, name)
VALUES ('30000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','Purchase RPC regression company');

-- The branch creator must be a member of the target company.
INSERT INTO public.user_roles (user_id, tenant_id, role, company_id, branch_id)
VALUES ('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','owner','30000000-0000-4000-8000-000000000001',NULL);

SELECT set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);

INSERT INTO public.branches (id, tenant_id, company_id, name, is_active)
VALUES ('40000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','Purchase RPC regression branch',true);

INSERT INTO public.user_roles (user_id, tenant_id, role, company_id, branch_id, hired_by)
VALUES
  ('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000001','cashier','30000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001'),
  ('20000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000001','cashier','30000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001');

INSERT INTO public.user_permission_overrides (tenant_id, user_id, permission_key, granted, granted_by)
VALUES
  ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002','purchases.create',false,'20000000-0000-4000-8000-000000000001'),
  ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002','purchases.manage',true,'20000000-0000-4000-8000-000000000001'),
  ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000003','purchases.manage',false,'20000000-0000-4000-8000-000000000001'),
  ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000003','purchases.view',true,'20000000-0000-4000-8000-000000000001'),
  ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000003','purchases.returns.create',true,'20000000-0000-4000-8000-000000000001');

INSERT INTO public.suppliers (id, tenant_id, name, is_active)
VALUES
  ('50000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','Active regression supplier',true),
  ('50000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000001','Inactive regression supplier',false);

INSERT INTO public.products (id, tenant_id, name, is_active)
VALUES ('60000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','Purchase RPC regression product',true);

SELECT set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
SET LOCAL ROLE authenticated;

SELECT lives_ok(
  $$SELECT public.create_purchase_with_items(
    '10000000-0000-4000-8000-000000000001',
    '40000000-0000-4000-8000-000000000001',
    '20000000-0000-4000-8000-000000000002',
    '50000000-0000-4000-8000-000000000001',
    'PURCHASE-RPC-MANAGE-ONLY',
    'Regression test',
    jsonb_build_array(jsonb_build_object(
      'product_id','60000000-0000-4000-8000-000000000001',
      'quantity',2,
      'cost_price',10
    ))
  )$$,
  'A branch cashier with purchases.manage but not purchases.create can receive a purchase'
);

RESET ROLE;

SELECT ok(
  EXISTS (
    SELECT 1 FROM public.purchases
    WHERE tenant_id='10000000-0000-4000-8000-000000000001'
      AND reference='PURCHASE-RPC-MANAGE-ONLY'
      AND total=20
  ),
  'The purchase ledger stores the server-calculated total'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM public.inventory_transactions it
    JOIN public.purchases p ON p.id=it.reference_id
    WHERE p.reference='PURCHASE-RPC-MANAGE-ONLY'
      AND it.reference_type='purchase'
      AND it.txn_type='in'
      AND it.quantity=2
  )
  AND EXISTS (
    SELECT 1 FROM public.inventory
    WHERE tenant_id='10000000-0000-4000-8000-000000000001'
      AND product_id='60000000-0000-4000-8000-000000000001'
      AND branch_id='40000000-0000-4000-8000-000000000001'
      AND quantity=2
  ),
  'Purchase receipt and inventory inflow commit together'
);

SELECT set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',true);
SET LOCAL ROLE authenticated;

SELECT lives_ok(
  $$SELECT public.create_purchase_return(
    '10000000-0000-4000-8000-000000000001',
    (SELECT id FROM public.purchases WHERE reference='PURCHASE-RPC-MANAGE-ONLY'),
    'Supplier return regression test',
    jsonb_build_array(jsonb_build_object(
      'purchase_item_id',
      (SELECT id FROM public.purchase_items WHERE purchase_id=(SELECT id FROM public.purchases WHERE reference='PURCHASE-RPC-MANAGE-ONLY')),
      'quantity',1
    ))
  )$$,
  'A branch cashier with purchases.returns.create but not purchases.manage can return a purchase'
);

RESET ROLE;

SELECT ok(
  EXISTS (
    SELECT 1 FROM public.purchase_returns r
    JOIN public.inventory_transactions it
      ON it.reference_id=r.id AND it.reference_type='purchase_return'
    WHERE r.purchase_id=(SELECT id FROM public.purchases WHERE reference='PURCHASE-RPC-MANAGE-ONLY')
      AND it.txn_type='out' AND it.quantity=-1
  )
  AND EXISTS (
    SELECT 1 FROM public.inventory
    WHERE tenant_id='10000000-0000-4000-8000-000000000001'
      AND product_id='60000000-0000-4000-8000-000000000001'
      AND branch_id='40000000-0000-4000-8000-000000000001'
      AND quantity=1
  ),
  'Purchase return ledger and inventory outflow commit together'
);

SELECT set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.create_purchase_with_items(
    '10000000-0000-4000-8000-000000000001',
    '40000000-0000-4000-8000-000000000001',
    '20000000-0000-4000-8000-000000000002',
    '50000000-0000-4000-8000-000000000002',
    'PURCHASE-RPC-INACTIVE-SUPPLIER',
    'Should be rejected',
    jsonb_build_array(jsonb_build_object(
      'product_id','60000000-0000-4000-8000-000000000001',
      'quantity',1,
      'cost_price',10
    ))
  )$$,
  '23503', NULL,
  'Inactive suppliers cannot be used to create purchases'
);

RESET ROLE;

SELECT ok(
  NOT EXISTS (SELECT 1 FROM public.purchases WHERE reference='PURCHASE-RPC-INACTIVE-SUPPLIER'),
  'Rejected inactive-supplier purchase leaves no financial record'
);

UPDATE public.branches
SET is_active=false
WHERE id='40000000-0000-4000-8000-000000000001';

SELECT set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.create_purchase_with_items(
    '10000000-0000-4000-8000-000000000001',
    '40000000-0000-4000-8000-000000000001',
    '20000000-0000-4000-8000-000000000002',
    '50000000-0000-4000-8000-000000000001',
    'PURCHASE-RPC-INACTIVE-BRANCH',
    'Should be rejected',
    jsonb_build_array(jsonb_build_object(
      'product_id','60000000-0000-4000-8000-000000000001',
      'quantity',1,
      'cost_price',10
    ))
  )$$,
  '23503', NULL,
  'Inactive branches cannot receive purchases'
);

RESET ROLE;

SELECT ok(
  NOT EXISTS (SELECT 1 FROM public.purchases WHERE reference='PURCHASE-RPC-INACTIVE-BRANCH'),
  'Rejected inactive-branch purchase leaves no financial record'
);

SELECT * FROM finish();
ROLLBACK;

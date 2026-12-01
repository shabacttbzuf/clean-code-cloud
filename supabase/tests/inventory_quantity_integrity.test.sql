BEGIN;
SELECT plan(3);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='public.inventory'::regclass
      AND conname='inventory_quantity_nonnegative'
      AND contype='c'
      AND convalidated
  ),
  'inventory quantity non-negative constraint is validated for all existing rows'
);

SELECT is(
  (SELECT count(*)::integer FROM public.inventory
   WHERE quantity < 0 OR quantity::text IN ('NaN','Infinity','-Infinity')),
  0,
  'all existing inventory balances are finite and non-negative'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='public.inventory'::regclass
      AND tgname='trg_immutable_tenant_scope'
      AND NOT tgisinternal
  )
  AND EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='public.inventory'::regclass
      AND tgname='trg_tenant_fk_inventory_branch_id_fkey'
      AND NOT tgisinternal
  ),
  'inventory tenant immutability and branch tenant guards remain installed'
);

SELECT * FROM finish();
ROLLBACK;

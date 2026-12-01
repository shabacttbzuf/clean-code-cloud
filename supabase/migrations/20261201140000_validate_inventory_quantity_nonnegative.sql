-- Validate the existing non-negative inventory balance invariant against all rows.
-- Production read-only reconciliation on 2026-12-01 found no negative or non-finite balances.
BEGIN;

ALTER TABLE public.inventory
  VALIDATE CONSTRAINT inventory_quantity_nonnegative;

COMMIT;

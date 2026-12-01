# Production migration reconciliation — 2026-12-01

## Scope and safety

- Repository: `shabacttbzuf/clean-code-cloud`.
- Supabase project ref: `elflszuqcznexrepblsz`.
- The production migration ledger currently returns 141 rows, but only 140 distinct normalized migration names.
- The remote ledger contains a duplicate normalized name `ads_storage_permission_scope` under versions `20261124230539` and `20261129010125`.
- The `main` migration manifest contains 145 source migrations; the current PR #159 branch contains 156 after adding eleven migrations for payroll atomicity, financial-history guards, POS/purchase/refund/return/customer/supplier payment idempotency, POS authorization, branch-scope hardening, and inventory constraint validation. The tenant-owner branch-creation migration is already present on `main` as a separate pending migration.
- The Supabase project currently exposes no database branches; in particular, `copilot-dev` does not exist.
- No migration was applied to production during this audit. Do not apply the pending migrations to the production branch.

A raw count comparison is not sufficient: several migration versions in the remote ledger use a different timestamp from the local filename, and several remote migration names are represented by later local migrations. Compare normalized migration names and inspect the resulting schema before replaying anything.

## Local source migrations not found under the same normalized name in the remote ledger

The following existing source files do not have a same-name ledger entry. Their effects were observed in the current production catalog, so they must not be replayed blindly:

| Local migration | Observed current database evidence |
| --- | --- |
| `allow_super_owners_tenant_admin_rls` | Super Owner checks and tenant/company-scoped policies are present in the current RLS catalog. |
| `company_branch_creator_isolation` | Current employee and branch policies use company/branch scope helpers and creator-company checks. |
| `enforce_company_branch_rls` | Current `company_scope_*` and `company_boundary_*` restrictive policies are present. |
| `scope_cash_sessions_to_company` | `company_scope_cash_sessions_*` policies are present. |
| `allow_company_members_to_read_assigned_company` | Company/branch read policies are present in the current catalog. |
| `secure_leave_decisions_and_deletion` | Current leave transition validation, self-approval prevention, and payroll-linked leave protection routines are present. |
| `audit_history_permission_reads` | `audit_logs_select` is constrained by the restrictive `audit.view` permission and company boundary policies. |
| `private_purchase_rpc_wrappers` | Private purchase creation/return routines and public wrappers are present; current function bodies validate purchase/return permissions, branch scope, supplier activity, and numeric inputs. |
| `allow_payroll_rerun_after_rejection` | This migration exists on `main` but is not in the production ledger; keep it pending with the atomic payroll change and do not replay it on production before staging. |
| `allow_tenant_owner_branch_creation` | This migration exists on `main` but is not in the production ledger; keep it pending until the full staged migration sequence is verified. |

These are catalog-level observations, not proof that every historical statement is byte-for-byte represented by the current source chain. Keep the original remote ledger entries and do not manufacture replacement timestamps. The current PR #159 adds eleven further local-only migrations listed below. Together with the two existing pending migrations on `main` (payroll rerun and tenant-owner branch creation), the staged sequence contains thirteen pending migrations; none should be replayed against production during reconciliation.

## Remote ledger entries with no matching local migration source

The following remote migration names were not found in the current source manifest or full database snapshot:

| Remote migration | Observed current database evidence / remaining action |
| --- | --- |
| `seed_restaurant_catalog_and_departments` | Data-seed migration. Current category/department/job-title/employment-type/expense-category row counts were inspected, but counts do not reconstruct the original seed values. Recover the original source or a trusted export before claiming full source parity; do not rerun seed inserts. |
| `allow_branch_scoped_staff_to_view_assigned_branch` | Current branch-scope policies are present. The exact original migration source is still missing. |
| `secure_leave_decisions_and_deletion_live_repair` | Current leave transition/self-approval protection routines are present. Preserve the remote ledger entry and recover the original SQL if exact historical reconstruction is required. |
| `ads_placements_branch_targeting` | Current marketing campaign branch-targeting policies are present. The original migration source is still missing. |
| `ads_placements_company_fk_index` | Current index `marketing_ad_placements_company_id_fk_idx` exists on `marketing_ad_placements(company_id)`. The original migration source is still missing. |

## Confirmed version-name mapping

The local migration `20261201010000_harden_purchase_rpc_numeric_and_supplier_validation.sql` corresponds to the production ledger entry named `harden_purchase_rpc_numeric_and_supplier_validation` (remote version `20261130215232`). The current purchase RPC definitions contain the expected supplier-active and non-finite numeric validation. This is a timestamp/name mapping difference, not a missing production change.

## Pending migrations — not applied to production

These thirteen migrations are staged on `main` and PR #159 and must be tested in order:

1. `20261201020000_allow_payroll_rerun_after_rejection.sql` — retains rejected payroll runs while permitting a corrected run for the same period.
2. `20261201030000_atomic_payroll_generation.sql` — moves payroll run/item/bonus/deduction writes into one authenticated database transaction.
3. `20261201040000_protect_financial_history_from_delete.sql` — blocks direct authenticated deletion of posted financial history and payroll records; pending bonuses/deductions remain removable until linked to a payroll item.
4. `20261201050000_enforce_pos_sale_create_permission.sql` — enforces `pos.create_sale`, authenticated cashier identity, branch membership, and active branch at the sales insert boundary, including SECURITY DEFINER POS checkout RPCs.
5. `20261201060000_pos_purchase_idempotency.sql` — stores request keys/fingerprints and makes POS/purchase retries return the original committed record instead of duplicating stock and cash movements.
6. `20261201070000_allow_tenant_owner_branch_creation.sql` — fixes tenant-owner branch creation while keeping company managers and branch-scoped owners restricted to their assigned scope.
7. `20261201080000_preserve_rejected_payroll_history.sql` — retains rejected payroll items and totals, backfills bonus/deduction detail snapshots before releasing source adjustments for a corrected rerun.
8. `20261201090000_idempotent_refunds_and_purchase_returns.sql` — makes refund and supplier-return retries return the original committed record rather than repeat a refund or stock deduction.
9. `20261201100000_idempotent_expense_creation.sql` — makes expense submissions idempotent while preserving the existing tenant/company/branch permission checks.
10. `20261201110000_customer_payment_idempotency_fingerprint.sql` — backfills SHA-256 fingerprints, serializes same-key customer collections, and rejects reuse of a payment key with a changed amount, method, session, or reference.
11. `20261201120000_harden_branch_access_tenant_scope.sql` — verifies branch/tenant ownership and prevents branch-scoped owners or managers from inheriting tenant-wide access.
12. `20261201130000_idempotent_supplier_payments.sql` — prevents duplicate supplier-payment ledger entries after network retries while enforcing `suppliers.manage`, tenant/branch scope, active supplier status, and cash-session ownership.
13. `20261201140000_validate_inventory_quantity_nonnegative.sql` — validates the existing non-negative inventory balance constraint against all rows after production read-only checks found no negative or non-finite balances.

The full database snapshot includes the repository's local migration chain. The production comparison currently identifies ten local-only migration names in `main`, twenty-one local-only names in PR #159 (the ten existing names plus eleven staged migrations), and five remote-only migration names; one additional remote ledger row is a duplicate normalized `ads_storage_permission_scope` name. The remaining 135 normalized migration names match after version-prefix and underscore/hyphen normalization. This is not a byte-for-byte reconstruction of production history while the five remote-only SQL sources remain unrecovered.
## Read-only production reconciliation findings

The following checks were run against the live production catalog and data using read-only SQL. No rows were modified.

- **Inventory:** 137 inventory balance rows; no negative or non-finite balances; no cross-tenant branch or product references. The sum of inventory transaction quantities matches every current inventory balance (0 mismatches).
- **Inventory transaction references:** 261 ledger rows (18 purchase receipts, 138 adjustments, 104 sales issues, and 1 refund receipt). All sale, purchase, and refund references match the correct tenant and branch (0 mismatches). Negative quantities on `sale` transactions are the expected stock-out convention, not negative on-hand inventory.
- **Sales and customer credit:** 43 sales (42 completed, 1 refunded). Three completed mixed/credit sales have 243.00 outstanding; customer collection entries total 100.00, leaving a net receivable of 143.00. These are credit balances, not overpayments or unexplained payment-ledger gaps.
- **Payroll:** 3 payroll runs, no duplicate non-rejected tenant/branch periods, and no orphan payroll items. The single paid run reconciles exactly. Two approved historical runs do not: one has no payroll items despite stored gross/net totals of 90,000.00; another has 10 items totaling 1,125,000.00 while its run header stores 1,635,000.00 (difference 510,000.00). These records were not changed. The new atomic payroll RPC now fails closed when an existing run has no items or when its stored totals differ from item sums; those historical records require a separate audited correction before they can be treated as reconciled.
- **Stock invariant:** the live `inventory_quantity_nonnegative` check exists but is not yet validated against all historical rows. The read-only scan found zero invalid balances, so PR #159 adds a migration to validate the constraint without rewriting inventory data.

## Required deployment sequence

1. Create or restore the intended `copilot-dev` Supabase branch (it is currently absent).
2. Apply the pending migrations to that branch in timestamp order.
3. Run a clean migration reset and the full pgTAP suite, then verify payroll generation/retry/rejection, sales/refunds, purchases/returns, stock, and cash-session behavior.
4. Compare the staged catalog with production and review the five remote-only migration sources.
5. Recover the original source for the five remote-only migrations and reconcile the duplicate `ads_storage_permission_scope` ledger record without deleting or rewriting production history.
6. Only after successful staging verification and explicit production authorization, apply the reviewed migrations to production.

**Current result:** source and live-schema reconciliation is partially complete; production deployment is intentionally blocked because the required `copilot-dev` branch is not available and the remote-only historical SQL sources have not all been recovered.

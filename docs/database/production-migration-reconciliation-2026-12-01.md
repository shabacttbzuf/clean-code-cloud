# Production migration reconciliation — 2026-12-01

## Scope and safety

- Repository: `shabacttbzuf/clean-code-cloud`.
- Supabase project ref: `elflszuqcznexrepblsz`.
- The production migration ledger currently returns 141 rows, but only 140 distinct normalized migration names.
- The remote ledger contains a duplicate normalized name `ads_storage_permission_scope` under versions `20261124230539` and `20261129010125`.
- The `main` migration manifest contains 160 source migrations. PR #161 (`082e9a7965c82efa8b5d35bbeb7307c6974f82e4`) added eleven migrations for atomic payroll, financial-history protection, POS authorization/idempotency, tenant/branch authorization, refunds/returns, expenses, customer/supplier payments, and private SECURITY DEFINER implementations behind public SECURITY INVOKER wrappers. Two follow-up migrations validate the existing inventory and leave-request constraints. The existing payroll-rerun migration also remains pending for production.
- The Supabase project currently exposes only the default `main` branch in the branch listing; a dedicated `copilot-dev` branch does not exist.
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
| `allow_payroll_rerun_after_rejection` | This migration exists on `main` but is not in the production ledger; keep it pending with the atomic payroll change and do not replay it on production before staging.

These are catalog-level observations, not proof that every historical statement is byte-for-byte represented by the current source chain. Keep the original remote ledger entries and do not manufacture replacement timestamps. The current comparison has 25 local-only source names: eight older migrations whose effects are visible in the live catalog, the payroll-rerun migration, and sixteen new migrations listed below. The latter seventeen files (payroll rerun plus sixteen new migrations) are pending staging verification; they are not permission to replay historical changes directly on production.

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

These migrations are staged in the current review branches and must be tested in order:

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
13. `20261201140000_private_idempotency_implementations.sql` — keeps exposed idempotency RPCs as SECURITY INVOKER wrappers and moves privileged retry/ledger writes into private SECURITY DEFINER implementations.
14. `20261201150000_validate_inventory_quantity_nonnegative.sql` — validates the existing inventory non-negative CHECK constraint after confirming all current rows satisfy it.
15. `20261201160000_validate_leave_request_constraints.sql` — validates existing positive-day, date-range, and rejected-by foreign-key constraints after confirming all current leave requests satisfy them.
16. `20261201170000_record_payroll_disbursements.sql` — records who paid an approved payroll run, the method and reference, requires an open branch cash session for cash payouts, makes the paid transition immutable, and includes cash payroll outflows in cash-session close totals.
17. `20261201180000_immutable_payroll_financial_history.sql` — prevents edits/deletes to paid or rejected payroll runs and item snapshots, blocks edits to linked bonuses/deductions, and permits only trusted rejection snapshot backfills and source-row unlinking.

The full database snapshot includes all 160 local source migrations. Read-only production checks found 137 inventory rows with zero negative/non-finite balances, but `inventory_quantity_nonnegative` remains `NOT VALID`; the new migration validates the existing constraint without rewriting stock. The single production leave request has zero invalid day counts, date ranges, or rejected-by references, but all three corresponding constraints remain `NOT VALID`; the follow-up migration validates them without changing leave records. The current normalized comparison identifies 25 local-only names: eight older migrations whose effects are observed in the live catalog and seventeen pending changes (the payroll-rerun migration plus sixteen new migrations). Five remote-only migration names and one duplicate normalized `ads_storage_permission_scope` ledger record remain unresolved. Twenty older UUID-style names match after normalizing underscores and hyphens. This is not byte-for-byte historical source parity while the five remote-only SQL sources remain unrecovered.

## Runtime compatibility gate

The production database currently lacks the new entry points required by the latest main client: atomic payroll generation (`run_monthly_payroll`), atomic payroll disbursement (`mark_payroll_paid`), standard/promotional POS checkout, purchase creation, purchase returns, sales refunds, expense creation, and supplier payments. A read-only catalog check returned no matching public/private functions for these nine entry-point names. The client intentionally fails closed when the idempotent RPCs are absent; it does not fall back to non-idempotent direct writes. Consequently, payroll generation and these financial write workflows are not operational against the current production database until the matching migrations are staged and applied. The pending financial-history delete guards, POS permission gate, branch-scope hardening, inventory constraint validation, leave-request constraint validation, and payroll disbursement recording are also not yet in the production ledger. A successful frontend deployment alone does **not** mean these workflows or protections are live. Keep this release gate visible until the complete pending migration chain has passed on `copilot-dev` and the matching database rollout is explicitly authorized. Customer collections still use the existing public RPC, while the stronger request-fingerprint migration remains pending.

## Required deployment sequence

1. Restore the existing intended `copilot-dev` Supabase branch (it is currently absent); do not create a replacement branch or use production as staging.
2. Apply the pending migrations to that branch in timestamp order.
3. Run a clean migration reset and the full pgTAP suite, then verify payroll generation/retry/rejection, sales/refunds, purchases/returns, stock, and cash-session behavior.
4. Compare the staged catalog with production and review the five remote-only migration sources.
5. Recover the original source for the five remote-only migrations and reconcile the duplicate `ads_storage_permission_scope` ledger record without deleting or rewriting production history.
6. Only after successful staging verification and explicit production authorization, apply the reviewed migrations to production.

**Current result:** source and live-schema reconciliation is partially complete; production deployment is intentionally blocked because the required `copilot-dev` branch is not available and the remote-only historical SQL sources have not all been recovered.

## Read-only production data integrity snapshot — 2026-12-02

The following checks were run against the live project using read-only aggregate/catalog queries. No production rows, policies, functions, or migration records were changed.

- Inventory: 137 product/branch balances; zero negative or non-finite quantities; zero orphaned product/branch references. All 137 product/branch balances exactly match the signed sum of their inventory transaction rows (zero mismatched pairs and zero quantity delta). The inventory ledger total is 13,140.000 units. The existing `inventory_quantity_nonnegative` constraint is still `NOT VALID` in production; validation remains pending staging.
- Sales and collections: 43 sales; zero negative sales/refund/purchase amounts; zero sales overpaid against recorded payments and customer collections; zero refunds exceeding recorded collections. The aggregate remaining customer balance is 143.00.
- Sales refunds: one refund with one line; no refunded line exceeds the original sold quantity; refund header and line totals match exactly (0.01 total).
- Purchases: four purchases; all purchase headers match the sum of their item lines (7,704.00 total). There are currently no purchase-return rows, so production data does not yet provide a live purchase-return example to reconcile.
- Referential checks: zero orphaned inventory rows and zero orphaned inventory-transaction product/branch references.
- Payroll: three runs (two approved, one paid) and eleven payroll items; one bonus and one deduction remain linked to the paid run. The new immutability migration adds guards only and does not rewrite these existing payroll rows.

These results establish that the current stored inventory balances and existing sample financial records reconcile at the time of the check. They do **not** prove that the latest idempotent RPCs are available in production or that end-to-end workflows are live: the runtime compatibility gate above still applies until the pending migration chain is staged and rolled out safely.

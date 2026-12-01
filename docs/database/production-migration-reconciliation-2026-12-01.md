# Production migration reconciliation — 2026-12-01

## Scope and safety

- Repository: `shabacttbzuf/clean-code-cloud`.
- Supabase project ref: `elflszuqcznexrepblsz`.
- The production migration ledger currently returns 141 rows, but only 140 distinct normalized migration names.
- The remote ledger contains a duplicate normalized name `ads_storage_permission_scope` under versions `20261124230539` and `20261129010125`.
- The `main` migration manifest now contains 158 source migrations after PR #161 merged as `082e9a7965c82efa8b5d35bbeb7307c6974f82e4`. This merge added twelve new migration files for atomic payroll, financial-history protection, POS authorization and idempotency, tenant/branch authorization hardening, refunds/returns, expenses, customer/supplier payments, and private SECURITY DEFINER implementations behind public SECURITY INVOKER wrappers. The payroll-rerun migration was already present in main and remains pending for production because it has no matching ledger entry.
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

These are catalog-level observations, not proof that every historical statement is byte-for-byte represented by the current source chain. Keep the original remote ledger entries and do not manufacture replacement timestamps. PR #161 added twelve new local-only migrations listed below; together with the existing payroll-rerun migration, the inventory constraint validation, and the leave-request constraint validation, these are fifteen pending changes, not production drift to reconcile by replaying.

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

The full database snapshot includes the repository's local migration chain. Migration `20261201150000_validate_inventory_quantity_nonnegative.sql` validates the already-existing inventory CHECK constraint after read-only production reconciliation found zero invalid rows among 137 inventory records; this is a metadata validation step, not a stock rewrite. The local/remote comparison currently identifies twenty local-only migration names, of which fifteen are pending changes (the payroll rerun migration, twelve new stacked migrations from PR #161, and two subsequent integrity-validation migrations) and five remote-only migration names; one additional remote ledger row is a duplicate normalized `ads_storage_permission_scope` name. Twenty older UUID-style migration names match after normalizing underscores and hyphens. This is not a byte-for-byte reconstruction of production history while the five remote-only source migrations remain unrecovered.

## Runtime compatibility gate

The production database currently lacks the new database entry points required by the latest main client: atomic payroll generation (`run_monthly_payroll`), POS checkout (standard and promotional), purchase creation, purchase returns, sales refunds, expense creation, and supplier payments. A read-only catalog check returned no matching public/private functions for these eight entry-point names. The client intentionally fails closed when the idempotent RPCs are absent; it does not fall back to non-idempotent direct writes. Consequently, payroll generation and these financial write workflows are not operational against the current production database until the matching migrations are staged and applied. The pending financial-history delete guards, POS permission gate, and branch-scope hardening are also not yet in the production ledger. Production currently still has permissive admin DELETE policies on sales, sale items, purchases, purchase items, and payroll records; the pending migration adds restrictive `USING (false)` policies for posted financial history and preserves payroll-linked bonuses/deductions. Until that migration is staged and applied, the database itself does not yet enforce the intended append-only financial history.

The current production `private.can_access_branch` definition also grants the Super Owner and tenant-owner bypasses before verifying that a non-null branch ID belongs to the requested tenant. This can return `true` for a branch ID paired with the wrong tenant. The pending `20261201120000_harden_branch_access_tenant_scope.sql` migration moves the branch-row/tenant check ahead of all bypasses and restricts tenant-wide bypasses to branchless scope; its pgTAP regressions passed in PR #161 CI. Do not claim production branch isolation is fully hardened until this migration is staged and deployed. A successful frontend deployment alone does **not** mean these workflows or protections are live. Keep this release gate visible until the complete pending migration chain has passed on `copilot-dev` and the matching database rollout is explicitly authorized. Customer collections still use the existing public RPC, while the stronger request-fingerprint migration remains pending.

## Production payroll data anomalies — manual reconciliation required

A read-only production audit found three payroll runs and no duplicate tenant/branch/period keys. One November 2026 run is `approved`, has a header gross/net of 90,000, but has **zero** payroll items. A second December 2026 `approved` run has 10 payroll items: header gross/net 1,635,000 versus item gross/net 1,125,000, a 510,000 difference; header and item bonus/deduction totals are both zero. The November 2026 `paid` run (one item) reconciles: gross 125,000, bonuses 5,000, deductions 1,000, net 124,000. No production rows were changed. These two anomalous runs must be reconciled against source attendance, employee salary snapshots, bonus/deduction records, approval evidence, and any actual payment evidence before any correction; do not delete, regenerate, or overwrite their accounting history. The atomic payroll RPC prevents new partial writes after rollout but does not repair these existing records.

## Required deployment sequence

1. Create or restore the intended `copilot-dev` Supabase branch (it is currently absent).
2. Apply the pending migrations to that branch in timestamp order.
3. Run a clean migration reset and the full pgTAP suite, then verify payroll generation/retry/rejection, sales/refunds, purchases/returns, stock, and cash-session behavior.
4. Compare the staged catalog with production and review the five remote-only migration sources.
5. Recover the original source for the five remote-only migrations and reconcile the duplicate `ads_storage_permission_scope` ledger record without deleting or rewriting production history.
6. Only after successful staging verification and explicit production authorization, apply the reviewed migrations to production.

**Current result:** source and live-schema reconciliation is partially complete; production deployment is intentionally blocked because the required `copilot-dev` branch is not available and the remote-only historical SQL sources have not all been recovered.

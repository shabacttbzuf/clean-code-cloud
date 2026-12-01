# Production migration reconciliation — 2026-12-01

## Scope and safety

- Repository: `shabacttbzuf/clean-code-cloud`.
- Supabase project ref: `elflszuqcznexrepblsz`.
- The production migration ledger currently returns 141 rows, but only 140 distinct normalized migration names.
- The remote ledger contains a duplicate normalized name `ads_storage_permission_scope` under versions `20261124230539` and `20261129010125`.
- The `main` migration manifest contains 145 source migrations; the PR #158 candidate contains 155 after adding ten migrations for payroll atomicity, financial-history guards, POS/purchase/refund/return/customer-payment/supplier-payment idempotency, POS authorization, and branch tenant-scope enforcement. PR #157 has been merged into `main`; its tenant-owner branch-creation migration is part of this baseline.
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
| `allow_payroll_rerun_after_rejection` | This migration exists on `main` but is not in the production ledger; keep it pending with the atomic payroll change and do not replay it on production before staging.

These are catalog-level observations, not proof that every historical statement is byte-for-byte represented by the current source chain. Keep the original remote ledger entries and do not manufacture replacement timestamps. PR #158 adds ten further local-only migrations listed below; they are pending changes, not production drift to reconcile by replaying.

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
6. `20261201070000_allow_tenant_owner_branch_creation.sql` — merged into `main` by PR #157; fixes the tenant-owner branch creation trigger without weakening RLS. It is still not applied to production.
7. `20261201080000_preserve_rejected_payroll_history.sql` — retains rejected payroll items and totals, backfills bonus/deduction detail snapshots before releasing source adjustments for a corrected rerun.
7. `20261201090000_idempotent_refunds_and_purchase_returns.sql` — makes refund and supplier-return retries return the original committed record rather than repeat a refund or stock deduction.
8. `20261201100000_idempotent_expense_creation.sql` — makes expense submissions idempotent while preserving the existing tenant/company/branch permission checks.
9. `20261201110000_customer_payment_idempotency_fingerprint.sql` — backfills SHA-256 fingerprints, serializes same-key customer collections, and rejects reuse of a payment key with a changed amount, method, session, or reference.
10. `20261201120000_harden_branch_access_tenant_scope.sql` — ensures even Super Owner and tenant-owner access checks verify that the requested branch actually belongs to the requested tenant.
11. `20261201130000_idempotent_supplier_payments.sql` — prevents duplicate supplier-payment ledger entries after network retries while enforcing `suppliers.manage`, tenant/branch scope, and the existing cash-session validation.

The full database snapshot includes the repository's local migration chain. The local/remote comparison currently identifies twenty local-only migration names, of which eleven are pending changes (the payroll rerun migration plus ten new stacked migrations) and five remote-only migration names; one additional remote ledger row is a duplicate normalized `ads_storage_permission_scope` name. Twenty older UUID-style migration names match after normalizing underscores and hyphens. This is not a byte-for-byte reconstruction of production history while the five remote-only source migrations remain unrecovered.

## Required deployment sequence

1. Create or restore the intended `copilot-dev` Supabase branch (it is currently absent).
2. Apply the pending migrations to that branch in timestamp order.
3. Run a clean migration reset and the full pgTAP suite, then verify payroll generation/retry/rejection, sales/refunds, purchases/returns, stock, and cash-session behavior.
4. Compare the staged catalog with production and review the five remote-only migration sources.
5. Recover the original source for the five remote-only migrations and reconcile the duplicate `ads_storage_permission_scope` ledger record without deleting or rewriting production history.
6. Only after successful staging verification and explicit production authorization, apply the reviewed migrations to production.

**Current result:** source and live-schema reconciliation is partially complete; production deployment is intentionally blocked because the required `copilot-dev` branch is not available and the remote-only historical SQL sources have not all been recovered.

import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p) => readFileSync(new URL(`../${p}`, import.meta.url), "utf8");

test("formatLocalDateKey and local month helpers use local calendar dates instead of UTC slices", async () => {
  const formatSource = read("src/lib/format.ts");
  assert.match(formatSource, /export function formatLocalDateKey/);
  assert.match(formatSource, /export function startOfLocalMonthKey/);
  assert.match(formatSource, /export function startOfLocalMonthISO/);
  assert.match(formatSource, /export function startOfLocalDayISO/);

  for (const file of [
    "src/routes/_authenticated/dashboard.tsx",
    "src/routes/_authenticated/branches.$branchId.tsx",
    "src/routes/_authenticated/companies.$companyId.tsx",
    "src/routes/_authenticated/hr.employees.tsx",
    "src/routes/_authenticated/hr.attendance.tsx",
    "src/routes/_authenticated/hr.compensation.tsx",
    "src/routes/_authenticated/hr.leaves.tsx",
  ]) {
    const src = read(file);
    assert.doesNotMatch(src, /new Date\(\)\.toISOString\(\)\.slice\(0,\s*10\)/, `${file} still uses UTC today slice`);
    assert.doesNotMatch(src, /startOfMonth\.slice\(0,\s*10\)/, `${file} still uses UTC startOfMonth slice`);
    assert.doesNotMatch(src, /start\.slice\(0,\s*10\)/, `${file} still uses UTC start slice`);
  }
});

test("operational list and dashboard pages paginate beyond the PostgREST 1000-row cap", () => {
  const expenses = read("src/routes/_authenticated/expenses.tsx");
  assert.doesNotMatch(expenses, /\.limit\(200\)/);
  assert.match(expenses, /fetchAllQueryRows/);

  const movements = read("src/routes/_authenticated/inventory.movements.tsx");
  assert.doesNotMatch(movements, /\.limit\(300\)/);
  assert.match(movements, /fetchAllQueryRows/);
  assert.match(movements, /fetchRowsByBatches/);

  const cashSessions = read("src/routes/_authenticated/cash-sessions.tsx");
  assert.doesNotMatch(cashSessions, /\.limit\(100\)/);
  assert.match(cashSessions, /fetchAllQueryRows/);
  assert.match(cashSessions, /fetchRowsByBatches/);

  const purchases = read("src/routes/_authenticated/purchases.tsx");
  assert.match(purchases, /fetchAllRows<Product>/);

  for (const file of [
    "src/routes/_authenticated/products.tsx",
    "src/routes/_authenticated/customers.tsx",
    "src/routes/_authenticated/promotions.tsx",
    "src/routes/_authenticated/hr.employees.tsx",
    "src/routes/_authenticated/hr.attendance.tsx",
    "src/routes/_authenticated/hr.compensation.tsx",
    "src/routes/_authenticated/hr.leaves.tsx",
  ]) {
    assert.match(read(file), /fetchAllQueryRows/, `${file} must paginate list queries`);
  }
});

test("void_sale_idempotent enforces permissions, branch scope, inventory restoration, and private definer isolation", () => {
  const migration = read("supabase/migrations/20261204020000_void_sale_idempotent.sql");
  assert.match(migration, /CREATE OR REPLACE FUNCTION private\.void_sale_idempotent/);
  assert.match(migration, /SECURITY DEFINER/);
  assert.match(migration, /SET search_path = pg_catalog, public, private, auth, pg_temp/);
  assert.match(migration, /CREATE OR REPLACE FUNCTION public\.void_sale_idempotent[\s\S]*LANGUAGE sql[\s\S]*SECURITY INVOKER/);
  assert.match(migration, /'sales\.void'/);
  assert.match(migration, /private\.can_access_branch/);
  assert.match(migration, /public\.apply_stock_change\(_tenant_id, v_line\.product_id, v_sale\.branch_id, v_line\.quantity\)/);
  assert.match(migration, /'sale_void'/);
  assert.match(migration, /Cannot void a cash sale from a closed cash session/);
  assert.match(migration, /Cannot void a sale with existing refunds/);
  const replayScopeMigration = read("supabase/migrations/20261208030000_scope_void_sale_idempotency_result.sql");
  assert.match(replayScopeMigration, /IF FOUND THEN[\\s\\S]*private\\.can_access_branch\\(v_actor_id, _tenant_id, v_sale\\.branch_id\\)[\\s\\S]*RETURN v_sale;/);


  const salesIndex = read("src/routes/_authenticated/sales.index.tsx");
  assert.match(salesIndex, /statusFilter/);
  assert.match(salesIndex, /s\.status === "void" \? a : a \+/);

  const saleDetail = read("src/routes/_authenticated/sales.$id.tsx");
  assert.match(saleDetail, /void_sale_idempotent/);
  assert.match(saleDetail, /printInvoiceWithFallback/);
  assert.match(saleDetail, /إلغاء الفاتورة/);
});

import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const migration = readFileSync(
  new URL("../supabase/migrations/20261201170000_record_payroll_disbursements.sql", import.meta.url),
  "utf8",
);
const handlerSource = readFileSync(new URL("../src/lib/hr.functions.ts", import.meta.url), "utf8");
const handler = handlerSource.split("export const markPayrollPaid =")[1]?.split("/**")[0] ?? "";
const ui = readFileSync(new URL("../src/routes/_authenticated/hr.payroll.tsx", import.meta.url), "utf8");

test("payroll payment records are persisted through one database RPC, not a status-only update", () => {
  assert.match(handler, /rpc\("mark_payroll_paid"/);
  assert.match(handler, /_payment_method: data\.payment_method/);
  assert.match(handler, /_cash_session_id: data\.cash_session_id/);
  assert.doesNotMatch(handler, /from\("payroll_runs"\)[\s\S]*?\.update\(/);
});

test("payroll UI requires a cash session or a non-cash payment reference", () => {
  assert.match(ui, /payroll-payment-cash-sessions/);
  assert.match(ui, /paymentMethod === "cash" \? paymentCashSessionId/);
  assert.match(ui, /!paymentReference\.trim\(\)/);
  assert.match(ui, /مرجع التحويل أو البطاقة/);
});

test("payroll disbursement is atomic, branch-bound and included in cash close", () => {
  assert.match(migration, /SELECT \* INTO v_run[\s\S]*FOR UPDATE/);
  assert.match(migration, /private\.can_access_payroll_run_record/);
  assert.match(migration, /public\.has_permission\(auth\.uid\(\), NEW\.tenant_id, 'payroll\.approve'\)/);
  assert.match(migration, /cash_session_id = _cash_session_id/);
  assert.match(migration, /FROM public\.payroll_runs pr[\s\S]*pr\.payment_method = 'cash'/);
  assert.match(migration, /Paid payroll history is immutable/);
});

test("payroll disbursement creates one immutable expense record", () => {
  assert.match(migration, /ADD COLUMN payroll_run_id uuid/);
  assert.match(migration, /expenses_tenant_payroll_run_unique/);
  assert.match(migration, /INSERT INTO public\.expenses/);
  assert.match(migration, /'الرواتب والأجور'/);
  assert.match(migration, /CREATE TRIGGER expenses_zz_guard_payroll_history/);
  assert.match(migration, /'expense_id', v_expense_id/);
  assert.match(migration, /ON CONFLICT \(tenant_id, payroll_run_id\)/);
  assert.doesNotMatch(migration, /v_run\.paid_by = v_actor/);
  assert.match(migration, /expenses_payroll_run_tenant_fkey/);
  assert.match(migration, /expenses_cash_session_scope_fkey/);
  assert.match(migration, /expenses_payroll_payment_details_check/);
  assert.match(migration, /expenses_payment_reference_length/);
});

test("payroll cannot be paid unless all employee snapshots reconcile with run totals", () => {
  assert.match(migration, /CREATE OR REPLACE FUNCTION private\.assert_payroll_run_reconciled/);
  assert.match(migration, /Payroll cannot be paid without employee item snapshots/);
  assert.match(migration, /Payroll totals must reconcile with employee snapshots before payment/);
  assert.match(migration, /pi\.gross < 0 OR pi\.net < 0/);
  assert.match(migration, /v_run\.total_gross < 0 OR v_run\.total_net < 0/);
  assert.match(migration, /PERFORM private\.assert_payroll_run_reconciled\(NEW\.tenant_id, NEW\.id\)/);
  assert.match(migration, /PERFORM private\.assert_payroll_run_reconciled\(_tenant_id, _run_id\)/);
});

test("customer cash collections increase expected cash while supplier and payroll payments reduce it", () => {
  assert.match(migration, /\+ coalesce\(\(SELECT sum\(cp\.amount\) FROM public\.customer_payments cp/);
  assert.match(migration, /- coalesce\(\(SELECT sum\(sp\.amount\) FROM public\.supplier_payments sp/);
  assert.match(migration, /- coalesce\(\(SELECT sum\(pr\.total_net\) FROM public\.payroll_runs pr/);
});

test("legacy paid payroll runs are explicitly identified instead of inventing missing payment details", () => {
  assert.match(ui, /سجل دفع قديم؛ لم تُحفظ فيه طريقة الصرف أو مرجعه/);
});

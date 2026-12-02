import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const source = readFileSync(new URL("../src/lib/hr.functions.ts", import.meta.url), "utf8");
const databaseTypes = readFileSync(new URL("../src/integrations/supabase/types.ts", import.meta.url), "utf8");
const migration = readFileSync(
  new URL("../supabase/migrations/20261201030000_atomic_payroll_generation.sql", import.meta.url),
  "utf8",
);
const handler = source.split("export const runMonthlyPayroll =")[1]?.split("export const approvePayroll =")[0] ?? "";

test("monthly payroll generation delegates all writes to one authenticated database transaction", () => {
  assert.match(handler, /supabase\.rpc\("run_monthly_payroll"/);
  assert.match(handler, /_tenant_id: data\.tenant_id/);
  assert.match(handler, /_branch_id: data\.branch_id \?\? null/);
  assert.match(handler, /_month: data\.month/);
  assert.match(handler, /_year: data\.year/);
  assert.doesNotMatch(handler, /supabaseAdmin|\.from\("payroll_runs"\)\.insert|\.from\("payroll_items"\)\.insert/);
  assert.ok(databaseTypes.includes("run_monthly_payroll: {"));
});

test("database payroll generation enforces actor permission and exact company/branch scope", () => {
  assert.match(migration, /private\.has_permission\(v_actor_id, _tenant_id, 'payroll\.run'\)/);
  assert.match(migration, /ur\.branch_id = _branch_id/);
  assert.match(migration, /ur\.company_id = v_actor_company_id/);
  assert.match(migration, /private\.can_access_creator_company\(_tenant_id, e\.created_by\)/);
});

test("payroll generation is serialized, overlap-safe, and claims bonus/deduction rows once", () => {
  assert.match(migration, /pg_advisory_xact_lock/);
  assert.match(migration, /v_existing_created_by IS DISTINCT FROM v_actor_id/);
  assert.match(migration, /Existing payroll cycle .* has no employee snapshots/);
  assert.match(migration, /Existing payroll cycle .* has inconsistent totals or item calculations/);
  assert.match(migration, /v_existing_invalid_items > 0/);
  assert.match(migration, /FOR UPDATE OF e/);
  assert.match(migration, /FOR UPDATE OF b/);
  assert.match(migration, /FOR UPDATE OF d/);
  assert.match(migration, /payroll_item_id IS NULL/);
  assert.match(migration, /pr\.status <> 'rejected'/);
});

test("monthly salary calculations deduct half-day attendance proportionally", () => {
  assert.match(migration, /v_half_day_absent := v_half_day_absent \+ 0\.5/);
  assert.match(migration, /v_unexcused_absent \+ v_half_day_absent/);
  assert.match(migration, /round\(\(v_unexcused_absent \+ v_half_day_absent\) \* v_daily_rate, 2\)/);
});

test("payroll rejects unsupported salary types and negative source amounts", () => {
  assert.match(migration, /v_salary_type NOT IN \('monthly', 'daily', 'hourly'\)/);
  assert.match(migration, /Payroll deductions exceed gross earnings/);
  assert.match(migration, /v_bonus\.amount < 0/);
  assert.match(migration, /v_deduction\.amount < 0/);
  assert.match(migration, /v_attendance\.hours_worked < 0/);
  assert.match(migration, /Negative salary or working-time configuration/);
});

test("approved paid leave is included in daily and hourly payroll earnings", () => {
  assert.match(migration, /lr\.status = 'approved'/);
  assert.match(migration, /lt\.is_paid/);
  assert.match(migration, /FOR SHARE OF lr, lt/);
  assert.match(migration, /v_present_days \+ v_paid_leave_days/);
  assert.match(migration, /v_paid_leave_days \* v_working_hours_per_day/);
});

test("attendance statuses and minute/hour inputs are accepted and consumed by payroll", () => {
  const attendance = readFileSync(new URL("../src/routes/_authenticated/hr.attendance.tsx", import.meta.url), "utf8");
  for (const field of ["late_minutes", "early_leave_minutes", "overtime_hours"]) {
    assert.ok(attendance.includes(field), `attendance UI must persist ${field}`);
    assert.ok(migration.includes(field), `payroll migration must consume ${field}`);
  }
  for (const status of ["absent_excused", "absent_unexcused", "weekly_holiday", "official_holiday", "annual_leave", "sick_leave", "mission", "training", "suspended"]) {
    assert.ok(attendance.includes(`value="${status}"`), `attendance UI must expose ${status}`);
    assert.ok(migration.includes(`'${status}'`), `payroll migration must support ${status}`);
  }
  assert.match(migration, /COALESCE\(early_leave_minutes::text, '0'\) NOT IN/);
  assert.match(migration, /v_total_late_minutes \+ v_total_early_leave_minutes/);
  assert.match(attendance, /endMinutes \+= 24 \* 60/);
  assert.match(attendance, /noWork\.includes\(nextStatus\)/);
  assert.match(attendance, /nextStatus === "half_day" \? "13:00" : "17:00"/);
  assert.match(attendance, /\? "present" : existing\?\.status \?\? "present"/);
});

test("payroll run, items, totals, and bonus/deduction links are written inside one function", () => {
  assert.match(migration, /INSERT INTO public\.payroll_runs/);
  assert.match(migration, /INSERT INTO public\.payroll_items/);
  assert.match(migration, /UPDATE public\.bonuses/);
  assert.match(migration, /UPDATE public\.deductions/);
  assert.match(migration, /UPDATE public\.payroll_runs/);
  assert.match(migration, /RETURN jsonb_build_object/);
});

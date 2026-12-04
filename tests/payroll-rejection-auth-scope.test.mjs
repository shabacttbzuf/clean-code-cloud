import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const migration = readFileSync(
  new URL("../supabase/migrations/20261204040000_secure_payroll_rejection_actor_scope.sql", import.meta.url),
  "utf8",
);
const hrSource = readFileSync(
  new URL("../src/lib/hr.functions.ts", import.meta.url),
  "utf8",
);

test("payroll rejection derives actor identity and verifies permission and record scope in the database", () => {
  assert.match(migration, /v_actor uuid := auth\.uid\(\)/);
  assert.match(migration, /_actor_id IS DISTINCT FROM v_actor/);
  assert.match(migration, /public\.has_permission\(v_actor, _tenant_id, 'payroll\.approve'\)/);
  assert.match(migration, /private\.can_access_payroll_run_record\(_tenant_id, _run_id\)/);
  assert.match(migration, /CREATE OR REPLACE FUNCTION private\.reject_payroll_run/);
  assert.match(migration, /CREATE OR REPLACE FUNCTION public\.reject_payroll_run[\s\S]*?SECURITY INVOKER/);
  assert.match(migration, /GRANT EXECUTE ON FUNCTION public\.reject_payroll_run[^;]+TO authenticated/);
  assert.doesNotMatch(migration, /GRANT EXECUTE ON FUNCTION public\.reject_payroll_run[^;]+TO service_role/);
});

test("payroll rejection server action uses the authenticated request client, not service role", () => {
  const start = hrSource.indexOf("export const rejectPayroll");
  const end = hrSource.indexOf("});", start);
  const rejectHandler = hrSource.slice(start, end);
  assert.match(rejectHandler, /context\.supabase\.rpc\("reject_payroll_run"/);
  assert.match(rejectHandler, /_actor_id: context\.userId/);
  assert.doesNotMatch(rejectHandler, /supabaseAdmin/);
});

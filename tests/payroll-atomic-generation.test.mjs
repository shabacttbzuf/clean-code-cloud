import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const source = readFileSync(new URL("../src/lib/hr.functions.ts", import.meta.url), "utf8");
const start = source.indexOf("export const runMonthlyPayroll");
const end = source.indexOf("\nexport const approvePayroll", start);
const handler = source.slice(start, end < 0 ? undefined : end);

test("payroll generation delegates every write to one atomic database RPC", () => {
  assert.match(handler, /create_payroll_run_atomic/);
  assert.doesNotMatch(handler, /\.from\("payroll_runs"\)\s*\.insert/);
  assert.doesNotMatch(handler, /\.from\("payroll_items"\)\s*\.insert/);
  assert.doesNotMatch(handler, /supabaseAdmin/);
  assert.match(handler, /hasCompanyWideMembership/);
  assert.match(handler, /hasBranchMembership/);
});

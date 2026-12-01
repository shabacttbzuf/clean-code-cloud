import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const atomic = readFileSync(
  new URL("../supabase/migrations/20261201030000_atomic_payroll_generation.sql", import.meta.url),
  "utf8",
);
const rejection = readFileSync(
  new URL("../supabase/migrations/20261201080000_preserve_rejected_payroll_history.sql", import.meta.url),
  "utf8",
);

test("payroll item rows snapshot adjustment identity, reason, type, amount and date", () => {
  assert.match(atomic, /ADD COLUMN IF NOT EXISTS bonus_details jsonb/);
  assert.match(atomic, /ADD COLUMN IF NOT EXISTS deduction_details jsonb/);
  assert.match(atomic, /'id', v_bonus\.id, 'amount', v_bonus\.amount, 'reason', v_bonus\.reason/);
  assert.match(atomic, /'type', v_bonus\.bonus_type, 'applied_date', v_bonus\.applied_date/);
  assert.match(atomic, /'id', v_deduction\.id, 'amount', v_deduction\.amount, 'reason', v_deduction\.reason/);
  assert.match(atomic, /'type', v_deduction\.deduction_type, 'applied_date', v_deduction\.applied_date/);
});

test("rejecting payroll backfills legacy details and retains item history while releasing source adjustments", () => {
  const snapshotAt = rejection.indexOf("UPDATE public.payroll_items pi");
  const bonusDetachAt = rejection.indexOf("UPDATE public.bonuses");
  const deductionDetachAt = rejection.indexOf("UPDATE public.deductions");
  assert.ok(snapshotAt >= 0 && snapshotAt < bonusDetachAt && snapshotAt < deductionDetachAt);
  assert.match(rejection, /bonus_details = COALESCE/);
  assert.match(rejection, /deduction_details = COALESCE/);
  assert.doesNotMatch(rejection, /DELETE\s+FROM\s+public\.payroll_items/i);
  assert.doesNotMatch(rejection, /total_(?:gross|net|bonuses|deductions)\s*=\s*0/i);
  assert.match(rejection, /SET payroll_item_id = NULL/);
  assert.match(rejection, /status = 'rejected'/);
});

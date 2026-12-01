import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const migration = readFileSync(
  new URL("../supabase/migrations/20261201160000_validate_leave_request_constraints.sql", import.meta.url),
  "utf8",
);
const pgTap = readFileSync(
  new URL("../supabase/tests/leave_request_constraints_integrity.test.sql", import.meta.url),
  "utf8",
);

test("existing leave request constraints are validated without rewriting business records", () => {
  assert.match(migration, /VALIDATE CONSTRAINT leave_requests_positive_days/);
  assert.match(migration, /VALIDATE CONSTRAINT leave_requests_valid_date_range/);
  assert.match(migration, /VALIDATE CONSTRAINT leave_requests_rejected_by_fkey/);
  assert.doesNotMatch(migration, /UPDATE\s+public\.leave_requests|DELETE\s+FROM\s+public\.leave_requests/i);
  assert.match(pgTap, /convalidated/);
  assert.match(pgTap, /rejected_by references point to existing auth users/);
});

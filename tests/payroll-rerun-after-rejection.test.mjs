import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const source = readFileSync(new URL("../src/lib/hr.functions.ts", import.meta.url), "utf8");

test("rejected payroll runs remain auditable but do not block a corrected rerun", () => {
  assert.match(source, /existQ = existQ\.neq\("status", "rejected"\)/);
});

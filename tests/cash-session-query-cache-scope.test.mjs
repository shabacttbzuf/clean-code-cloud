import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const source = readFileSync(
  new URL("../src/routes/_authenticated/cash-sessions.tsx", import.meta.url),
  "utf8",
);

test("cash session list cache is isolated by user and active company/branch scope", () => {
  assert.match(
    source,
    /queryKey:\s*\["cash-sessions", tenantId, userId, membership\?\.company_id, membership\?\.branch_id, isSuperOwner\]/,
  );
});

test("expected cash cache is isolated by user, tenant, company, branch, and session", () => {
  assert.match(
    source,
    /queryKey:\s*\["session-expected-cash", tenantId, userId, membership\?\.company_id, membership\?\.branch_id, closingId\?\.id\]/,
  );
});

test("cash session mutations continue to invalidate the complete scoped cache family", () => {
  assert.match(source, /invalidateQueries\(\{ queryKey: \["cash-sessions"\] \}\)/);
});

import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const source = readFileSync(
  new URL("../supabase/functions/system-health-audit/index.ts", import.meta.url),
  "utf8",
);

test("server audit endpoint validates the caller and audit.view permission", () => {
  assert.match(source, /req\.headers\.get\("Authorization"\)/);
  assert.match(source, /auth\.getUser\(token\)/);
  assert.match(source, /rpc\("get_my_permissions"/);
  assert.match(source, /permissions\.includes\("audit\.view"\)/);
  assert.match(source, /UUID_PATTERN\.test\(tenantId\)/);
});

test("database inventory uses the caller JWT and zero-row HEAD probes", () => {
  assert.match(source, /method: "HEAD"/);
  assert.match(source, /url\.searchParams\.set\("limit", "0"\)/);
  assert.match(source, /Authorization: `Bearer \${token}`/);
  assert.match(source, /MAX_RESOURCES = 80/);
  assert.match(source, /CONCURRENCY = 5/);
  assert.match(source, /cache: "no-store"/);
});

test("the endpoint never reads a service-role secret or performs database writes", () => {
  assert.doesNotMatch(source, /SUPABASE_SERVICE_ROLE_KEY|SUPABASE_SECRET_KEYS/);
  assert.doesNotMatch(source, /\.insert\(|\.update\(|\.upsert\(|\.delete\(/);
  assert.doesNotMatch(source, /method: "(POST|PUT|PATCH|DELETE)"/);
});

test("the endpoint restricts browser origins and does not return raw upstream errors", () => {
  assert.match(source, /APP_ALLOWED_ORIGINS/);
  assert.match(source, /Origin not allowed/);
  assert.match(source, /Unexpected audit service error/);
});

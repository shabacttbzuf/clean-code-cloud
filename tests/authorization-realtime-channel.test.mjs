import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

const source = await readFile(
  new URL("../src/hooks/use-active-tenant.ts", import.meta.url),
  "utf8",
);

test("authorization realtime channel uses a unique topic for each effect lifecycle", () => {
  assert.match(source, /channelInstanceId/);
  assert.ok(
    source.includes("channel(`authorization-state:${user.id}:${activeId}:${channelInstanceId}`)"),
    "channel topic should include the per-effect lifecycle identifier",
  );
  assert.match(source, /globalThis\.crypto\?\.randomUUID\?\./);
});

test("all authorization callbacks are registered before the channel is subscribed", () => {
  const effectStart = source.indexOf("const channel = supabase");
  const subscribe = source.indexOf(".subscribe()", effectStart);
  assert.notEqual(effectStart, -1, "authorization channel should be created");
  assert.notEqual(subscribe, -1, "authorization channel should be subscribed");
  const registrations = source.slice(effectStart, subscribe);
  assert.equal((registrations.match(/\.on\("postgres_changes"/g) ?? []).length, 4);
});

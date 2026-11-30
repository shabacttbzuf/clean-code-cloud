import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

const config = await readFile(new URL("../capacitor.config.ts", import.meta.url), "utf8");
const fallback = await readFile(new URL("../android-web/index.html", import.meta.url), "utf8");
const docs = await readFile(new URL("../docs/android-web-wrapper.md", import.meta.url), "utf8");

test("Capacitor debug wrapper uses the Termux loopback server", () => {
  assert.match(config, /http:\/\/127\.0\.0\.1:5173/);
  assert.match(config, /CAPACITOR_SERVER_URL/);
  assert.match(config, /isLocalHttp/);
  assert.match(config, /allowMixedContent: false/);
});

test("Capacitor refuses non-loopback cleartext URLs", () => {
  assert.match(config, /Cleartext is allowed only for the local Termux loopback server/);
  assert.match(config, /serverUrl\.startsWith\("http:\/\/"\) && !isLocalHttp/);
});

test("Android fallback explains how to start the existing web application", () => {
  assert.match(fallback, /bun run dev --host 0\.0\.0\.0/);
  assert.match(docs, /تطبيق ويب واحداً/);
  assert.match(docs, /ليس إصدار إنتاج/);
});

import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const root = readFileSync(new URL("../src/routes/__root.tsx", import.meta.url), "utf8");

test("theme-color is emitted as a meta tag, not an invalid link descriptor", () => {
  const head = root.match(/head:\s*\(\)\s*=>\s*\(\{([\s\S]*?)\n\s*\}\),\s*shellComponent/);
  assert.ok(head, "root head descriptor exists");
  const meta = head[1].match(/meta:\s*\[([\s\S]*?)\],\s*links:/);
  const links = head[1].match(/links:\s*\[([\s\S]*?)\]/);
  assert.ok(meta, "meta descriptor exists");
  assert.match(meta[1], /name:\s*"theme-color",\s*content:\s*"#102b4e"/);
  assert.ok(links, "links descriptor exists");
  assert.doesNotMatch(links[1], /name:\s*"theme-color"/);
});

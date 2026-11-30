import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const dialog = readFileSync(new URL("../src/components/ui/dialog.tsx", import.meta.url), "utf8");

test("dialog close control has an accessible Arabic label and a 40px touch target", () => {
  assert.match(dialog, /<DialogPrimitive\.Close aria-label="إغلاق"/);
  assert.match(dialog, /left-3 top-3 inline-grid h-10 w-10 place-items-center/);
  assert.match(dialog, /touch-manipulation/);
  assert.match(dialog, /<span className="sr-only">إغلاق<\/span>/);
});

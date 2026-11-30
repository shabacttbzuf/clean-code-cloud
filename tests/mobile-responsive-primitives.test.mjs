import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
const table = read("../src/components/ui/table.tsx");
const chart = read("../src/components/ui/chart.tsx");
const dialog = read("../src/components/ui/dialog.tsx");
const styles = read("../src/styles.css");

test("shared tables retain horizontal touch scrolling without removing design hooks", () => {
  assert.match(table, /data-design-table-container/);
  assert.match(table, /responsive-table-wrap/);
  assert.match(styles, /\[data-design-table-container\], \.responsive-table-wrap/);
  assert.match(styles, /overscroll-behavior-x:\\s*contain/);
});

test("charts can shrink inside narrow responsive containers", () => {
  assert.match(chart, /aspect-video w-full min-w-0 max-w-full/);
  assert.match(chart, /recharts-responsive-container\]:min-w-0/);
});

test("dialogs use viewport-safe sizing on phones and full available width on larger screens", () => {
  assert.match(dialog, /w-\[calc\(100vw-1rem\)\]/);
  assert.match(dialog, /max-h-\[calc\(100dvh-1rem\)\]/);
  assert.match(dialog, /sm:w-full/);
});

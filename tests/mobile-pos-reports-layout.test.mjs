import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");

test("POS page and invoice action bar reflow on narrow screens", () => {
  const pos = read("../src/routes/_authenticated/pos.tsx");
  const css = read("../src/styles.css");
  assert.match(pos, /pos-page flex h-auto min-h-0/);
  assert.match(pos, /pos-mobile-invoice flex flex-wrap/);
  assert.match(css, /\.pos-mobile-invoice > div:first-child \{ flex: 1 1 100%; min-width: 0; \}/);
  assert.match(css, /@media \(max-width: 380px\)/);
});

test("report tabs scroll horizontally instead of squeezing four columns on phones", () => {
  const reports = read("../src/routes/_authenticated/reports.tsx");
  assert.match(reports, /responsive-report-tabs flex w-full max-w-full justify-start overflow-x-auto/);
});

test("settings form fields use a single column on phone widths", () => {
  const settings = read("../src/routes/_authenticated/settings.tsx");
  assert.match(settings, /grid grid-cols-1 gap-3 sm:grid-cols-2/);
});

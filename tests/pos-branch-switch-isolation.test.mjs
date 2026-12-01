import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const pos = readFileSync(new URL("../src/routes/_authenticated/pos.tsx", import.meta.url), "utf8");

test("POS validates restored branch against the current user's allowed branch list", () => {
  assert.match(pos, /if \(!branches\.isSuccess\) return;/);
  assert.match(pos, /allowedBranches\.some\(\(branch\) => branch\.id === branchId\)/);
  assert.match(pos, /const fallbackBranchId = membership\?\.branch_id[\s\S]*allowedBranches\[0\]\?\.id \?\? null/);
});

test("changing branch preserves the old invoice only as a draft under the old branch key", () => {
  assert.match(pos, /const previousContext = previousBranchContextRef\.current/);
  assert.match(pos, /previousDraftKey = `\$\{DRAFTS_KEY\}:\$\{tenantId \?\? "none"\}:\$\{userId \?\? "none"\}:\$\{previousBranchId \?\? "none"\}`/);
  assert.match(pos, /saveDrafts\(\[branchDraft, \.\.\.previousDrafts\]\.slice\(0, 100\), previousDraftKey\)/);
  assert.match(pos, /previousContext\.tenantId !== tenantId \|\| previousContext\.userId !== userId \|\| previousContext\.branchId !== branchId/);\n  assert.match(pos, /setCart\(\[\]\)/);
  assert.match(pos, /setSelectedCustomerId\("none"\)/);
  assert.match(pos, /setSelectedPromotionId\("")/);
  assert.match(pos, /setSelectedTableId\("none"\)/);
  assert.match(pos, /setPaidAmount\("")/);
  assert.match(pos, /setReviewOpen\(false\)/);
});

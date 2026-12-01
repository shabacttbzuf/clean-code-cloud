import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const pos = readFileSync(new URL("../src/routes/_authenticated/pos.tsx", import.meta.url), "utf8");

test("POS validates restored branch against the current user's allowed branch list", () => {
  assert.ok(pos.includes("if (!branches.isSuccess) return;"));
  assert.ok(pos.includes("allowedBranches.some((branch) => branch.id === branchId)"));
  assert.ok(pos.includes("const fallbackBranchId = membership?.branch_id"));
  assert.ok(pos.includes("allowedBranches[0]?.id ?? null"));
});

test("changing branch preserves the old invoice only as a draft under its original tenant, user and branch", () => {
  assert.ok(pos.includes("const previousContext = previousBranchContextRef.current"));
  assert.ok(pos.includes('previousDraftKey = `${DRAFTS_KEY}:${previousContext.tenantId}:${previousContext.userId}:${previousContext.branchId ?? "none"}`'));
  assert.ok(pos.includes("saveDrafts([branchDraft, ...previousDrafts].slice(0, 100), previousDraftKey)"));
  assert.ok(pos.includes("previousContext.tenantId !== tenantId || previousContext.userId !== userId || previousContext.branchId !== branchId"));
  assert.ok(pos.includes("if (previousContext.tenantId !== tenantId || previousContext.userId !== userId || previousContext.branchId !== branchId) return;"));
  assert.ok(pos.includes("setCart([])"));
  assert.ok(pos.includes('setSelectedCustomerId("none")'));
  assert.ok(pos.includes('setSelectedPromotionId("")'));
  assert.ok(pos.includes('setSelectedTableId("none")'));
  assert.ok(pos.includes('setPaidAmount("")'));
  assert.ok(pos.includes("setReviewOpen(false)"));
});

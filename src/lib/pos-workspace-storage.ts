export function posWorkspaceStorageKey(scope: {
  tenantId?: string | null;
  userId?: string | null;
  companyId?: string | null;
  branchId?: string | null;
}): string {
  return `pos-workspace-v1:${scope.tenantId ?? "none"}:${scope.userId ?? "none"}:${scope.companyId ?? "none"}:${scope.branchId ?? "none"}`;
}

export function legacyPosWorkspaceStorageKey(scope: {
  tenantId?: string | null;
  userId?: string | null;
}): string {
  return `pos-workspace-v1:${scope.tenantId ?? "none"}:${scope.userId ?? "none"}`;
}

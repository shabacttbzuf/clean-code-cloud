import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const launcher = readFileSync(new URL("../src/components/app-launcher.tsx", import.meta.url), "utf8");
const sidebar = readFileSync(new URL("../src/components/app-sidebar.tsx", import.meta.url), "utf8");
const layout = readFileSync(new URL("../src/routes/_authenticated/route.tsx", import.meta.url), "utf8");
const routeTree = readFileSync(new URL("../src/routeTree.gen.ts", import.meta.url), "utf8");

test("launcher uses the existing navigation catalog and is mounted in the authenticated layout", () => {
  assert.match(launcher, /\.\.\.appNavigationGroups/);
  assert.match(launcher, /to=\{item\.url as any\}/);
  assert.match(sidebar, /export const appNavigationGroups/);
  assert.match(layout, /<AppLauncher\s*\/>/);
});

test("launcher fails closed when permission data is unavailable and respects Super Owner", () => {
  assert.match(launcher, /useActiveTenant\(\)/);
  assert.match(launcher, /!permissionsError && permissions\.has\(item\.permission\)/);
  assert.match(launcher, /permissionsError \? <p role="alert"/);
  assert.match(launcher, /permissionsLoading && !isSuperOwner/);
});

test("launcher route registry contains only registered non-parameterized routes", () => {
  const routeSection = routeTree.split("export interface FileRoutesByFullPath {")[1]?.split("}")[0] ?? "";
  const actualRoutes = new Set(
    [...routeSection.matchAll(/^\s*'([^']+)': typeof Authenticated/mg)]
      .map((match) => match[1].replace(/\/$/, ""))
      .filter((path) => !path.includes("$")),
  );
  const launcherSection = launcher.match(/const APP_LAUNCHER_ROUTE_PATHS = new Set\(\[([\s\S]*?)\]\);/)?.[1] ?? "";
  const launcherRoutes = [...launcherSection.matchAll(/"([^"]+)"/g)].map((match) => match[1]);
  assert.ok(launcherRoutes.length > 0, "launcher route registry must not be empty");
  for (const path of launcherRoutes) assert.ok(actualRoutes.has(path), `launcher path is not registered: ${path}`);
});

test("launcher uses a flat searchable app grid without favorites or recent-usage sections", () => {
  assert.match(launcher, /ابحث عن تطبيق/);
  assert.match(launcher, /const items = useMemo\(\(\) => groups\.flatMap/);
  assert.match(launcher, /grid-cols-3/);
  assert.match(launcher, /event\.key === "Escape"/);
  assert.match(launcher, /pointerdown/);
  assert.doesNotMatch(launcher, /ras-app-launcher-favorites-v1/);
  assert.doesNotMatch(launcher, /ras-app-launcher-usage-v1/);
  assert.doesNotMatch(launcher, /الأكثر استخداماً|المفضلة|المستخدمة مؤخراً/);
});

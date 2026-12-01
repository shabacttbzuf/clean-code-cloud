const assert = require("node:assert/strict");
const { chromium } = require(process.env.PLAYWRIGHT_PATH);

const viewports = [
  { width: 320, height: 720, label: "small Android portrait" },
  { width: 360, height: 800, label: "Android compact portrait" },
  { width: 390, height: 844, label: "Android standard portrait" },
  { width: 430, height: 932, label: "large phone portrait" },
  { width: 844, height: 390, label: "phone landscape" },
  { width: 768, height: 1024, label: "tablet portrait" },
];

(async () => {
  const browser = await chromium.launch({ headless: true, args: ["--no-sandbox"] });
  try {
    const context = await browser.newContext({
      viewport: { width: 320, height: 720 },
      isMobile: true,
      deviceScaleFactor: 1,
      serviceWorkers: "block",
    });
    const page = await context.newPage();
    const pageErrors = [];
    const consoleErrors = [];
    const failedRequests = [];
    page.on("pageerror", (error) => pageErrors.push(error.message));
    page.on("console", (message) => {
      if (message.type() === "error") consoleErrors.push(message.text());
    });
    page.on("requestfailed", (request) => {
      failedRequests.push({ url: request.url(), error: request.failure()?.errorText });
    });

    const response = await page.goto("http://127.0.0.1:4173/auth", { waitUntil: "domcontentloaded" });
    try {
      await page.locator("#l-email").waitFor({ state: "visible", timeout: 30_000 });
    } catch (error) {
      throw new Error(JSON.stringify({
        message: error.message,
        responseStatus: response?.status(),
        url: page.url(),
        title: await page.title(),
        body: (await page.locator("body").innerText().catch(() => "")).slice(0, 3000),
        pageErrors,
        consoleErrors,
        failedRequests,
      }, null, 2));
    }

    async function assertNoHorizontalOverflow(label) {
      const metrics = await page.evaluate(() => ({
        viewport: window.innerWidth,
        documentWidth: document.documentElement.scrollWidth,
        bodyWidth: document.body.scrollWidth,
        controls: [...document.querySelectorAll("input, button")]
          .filter((element) => element.getClientRects().length > 0)
          .map((element) => ({
            name: element.getAttribute("aria-label") || element.id || element.textContent?.trim() || element.tagName,
            rect: element.getBoundingClientRect().toJSON(),
          })),
      }));
      assert.ok(
        metrics.documentWidth <= metrics.viewport + 1,
        `${label}: document overflows horizontally (${metrics.documentWidth}px > ${metrics.viewport}px)`,
      );
      assert.ok(
        metrics.bodyWidth <= metrics.viewport + 1,
        `${label}: body overflows horizontally (${metrics.bodyWidth}px > ${metrics.viewport}px)`,
      );
      assert.ok(metrics.controls.length >= 3, `${label}: expected visible form controls`);
      for (const { name, rect } of metrics.controls) {
        assert.ok(rect.left >= -1 && rect.right <= metrics.viewport + 1,
          `${label}: ${name} control is outside the viewport: ${JSON.stringify(rect)}`);
      }
    }

    for (const viewport of viewports) {
      await page.setViewportSize({ width: viewport.width, height: viewport.height });
      await page.waitForTimeout(80);
      await assertNoHorizontalOverflow(viewport.label);
    }

    await page.getByRole("tab", { name: "حساب جديد" }).click();
    await page.locator("#s-name").waitFor({ state: "visible" });
    await page.setViewportSize({ width: 320, height: 720 });
    await assertNoHorizontalOverflow("signup form at 320px");

    assert.deepEqual(pageErrors, [], "Responsive auth page raised uncaught browser errors");
    console.log("Mobile responsive Chromium acceptance passed: login and signup fit 320/360/390/430px phones, landscape, and tablet widths without page-level horizontal overflow.");
  } finally {
    await browser.close();
  }
})().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});

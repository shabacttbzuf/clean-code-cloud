import test from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

const invoiceSource = readFileSync(new URL("../src/lib/invoice-pdf.ts", import.meta.url), "utf8");
const notifHookSource = readFileSync(new URL("../src/hooks/use-notification-sync.ts", import.meta.url), "utf8");
const kitchenSource = readFileSync(new URL("../src/routes/_authenticated/kitchen.tsx", import.meta.url), "utf8");

test("buildInvoiceSummaryLines formats complete Arabic receipt metadata", async () => {
  const { buildInvoiceSummaryLines } = await import("../src/lib/invoice-pdf.ts");
  const lines = buildInvoiceSummaryLines({
    invoice_no: 4201,
    created_at: "2026-12-01T14:30:00.000Z",
    branch_name: "فرع صنعاء الرئيسي",
    company_name: "شركة الوتيري للتجارة",
    cashier_name: "أحمد علي",
    tax_number: "3000123456",
    currency: "ر.ي",
    subtotal: 2500,
    discount: 100,
    tax_amount: 120,
    delivery_fee: 300,
    total: 2820,
    paid_amount: 2000,
    due_amount: 820,
    payment_method: "transfer",
    order_type: "delivery",
    delivery_customer_name: "خالد محمد",
    delivery_customer_phone: "770000111",
    delivery_address: "شارع الستين",
    items: [
      { product_name: "مندي لحم", quantity: 2, unit_price: 1250, line_total: 2500 },
    ],
  });

  const joined = lines.join("\n");
  assert.match(joined, /فرع صنعاء الرئيسي/);
  assert.match(joined, /الرقم الضريبي: 3000123456/);
  assert.match(joined, /نوع الطلب: توصيل/);
  assert.match(joined, /عميل التوصيل: خالد محمد · 770000111/);
  assert.match(joined, /مندي لحم × 2/);
  assert.match(joined, /المدفوع:/);
  assert.match(joined, /المتبقي:/);
  assert.match(joined, /طريقة الدفع: تحويل \/ محفظة/);
});

test("generateInvoicePDF supports Cairo RTL canvas shaping and emits a valid PDF blob", async () => {
  assert.match(invoiceSource, /renderArabicReceiptImage/);
  assert.match(invoiceSource, /"Cairo"/);
  assert.match(invoiceSource, /direction\s*=\s*"rtl"/);

  const { generateInvoicePDF } = await import("../src/lib/invoice-pdf.ts");
  const blob = await generateInvoicePDF({
    invoice_no: 101,
    created_at: "2026-12-01T10:00:00.000Z",
    branch_name: "Main Branch",
    cashier_name: "Cashier 1",
    currency: "SAR",
    subtotal: 100,
    discount: 0,
    tax_amount: 15,
    total: 115,
    payment_method: "cash",
    items: [{ product_name: "Coffee", quantity: 2, unit_price: 50, line_total: 100 }],
  });

  assert.ok(blob instanceof Blob);
  const text = await blob.text();
  assert.ok(text.startsWith("%PDF-"), "Expected valid %PDF- output header");
});

test("buildInvoiceHTML strips unsafe logo URLs while keeping HTTPS logos", async () => {
  const { buildInvoiceHTML } = await import("../src/lib/invoice-pdf.ts");
  const unsafeHtml = buildInvoiceHTML({
    invoice_no: 1,
    created_at: "2026-12-01T10:00:00.000Z",
    branch_name: "فرع",
    cashier_name: "كاشير",
    currency: "ر.ي",
    subtotal: 10,
    discount: 0,
    tax_amount: 0,
    total: 10,
    payment_method: "cash",
    logo_url: "javascript:alert(1)",
    items: [],
  });
  assert.doesNotMatch(unsafeHtml, /javascript:alert/);

  const safeHtml = buildInvoiceHTML({
    invoice_no: 2,
    created_at: "2026-12-01T10:00:00.000Z",
    branch_name: "فرع",
    cashier_name: "كاشير",
    currency: "ر.ي",
    subtotal: 10,
    discount: 0,
    tax_amount: 0,
    total: 10,
    payment_method: "cash",
    logo_url: "https://cdn.example.com/logo.png",
    items: [],
  });
  assert.match(safeHtml, /https:\/\/cdn\.example\.com\/logo\.png/);
});

test("realtime subscriptions isolate channel IDs with useId and avoid CLOSED retry loops", () => {
  assert.match(notifHookSource, /useId\(/);
  assert.match(notifHookSource, /\$\{channelInstanceId\}/);
  assert.doesNotMatch(notifHookSource, /status\s*===\s*"CLOSED"/);

  assert.match(kitchenSource, /useId\(/);
  assert.match(kitchenSource, /\$\{kitchenChannelId\}/);
  assert.match(kitchenSource, /\[qc,\s*tenantId,\s*branchId,\s*userId\]/);
});

test("authenticated routes use accessible confirm dialogs and never native window.confirm or window.alert", () => {
  const routesDir = new URL("../src/routes/_authenticated/", import.meta.url);
  for (const entry of readdirSync(routesDir)) {
    if (!entry.endsWith(".tsx")) continue;
    const content = readFileSync(join(routesDir.pathname, entry), "utf8");
    assert.doesNotMatch(content, /\bwindow\.confirm\s*\(/, `Found window.confirm in ${entry}`);
    assert.doesNotMatch(content, /\bwindow\.alert\s*\(/, `Found window.alert in ${entry}`);
    assert.doesNotMatch(content, /(?:^|[^.\w])confirm\s*\(\s*["'`]/m, `Found native confirm(string) in ${entry}`);
  }
});

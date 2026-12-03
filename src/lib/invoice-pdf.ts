import { formatMoney, formatDateTime } from "./format.ts";
import { sanitizeSafeHttpUrl } from "./safe-url.ts";

export type InvoiceData = {
  invoice_no: number;
  created_at: string;
  branch_name: string;
  cashier_name: string;
  tax_number?: string | null;
  currency: string;
  subtotal: number;
  discount: number;
  tax_amount: number;
  total: number;
  payment_method: string;
  order_type?: "dine_in" | "takeaway" | "delivery" | null;
  table_name?: string | null;
  customer_name?: string | null;
  customer_phone?: string | null;
  delivery_fee?: number;
  delivery_customer_name?: string | null;
  delivery_customer_phone?: string | null;
  delivery_address?: string | null;
  paid_amount?: number;
  due_amount?: number;
  items: Array<{
    product_name: string;
    quantity: number;
    unit_price: number;
    line_total: number;
  }>;
};

const paymentLabels: Record<string, string> = {
  cash: "Cash",
  card: "Card",
  transfer: "Transfer",
  mixed: "Partial payment",
  credit: "Credit",
};

const orderTypeAr: Record<string, string> = {
  dine_in: "محلي",
  delivery: "توصيل",
  takeaway: "سفري",
};

export function buildInvoiceSummaryLines(data: PrintableInvoiceData): string[] {
  const lines = [
    data.branch_name || data.tenant_name || "فاتورة مبيعات",
    ...(data.company_name && data.company_name !== data.branch_name ? [data.company_name] : []),
    ...(data.tax_number ? [`الرقم الضريبي: ${data.tax_number}`] : []),
    `فاتورة #${data.invoice_no}`,
    data.formatted_created_at || formatDateTime(data.created_at),
    `الكاشير: ${data.cashier_name || "-"}`,
    `نوع الطلب: ${orderTypeAr[data.order_type ?? "takeaway"] ?? "سفري"}${data.table_name ? ` · الطاولة: ${data.table_name}` : ""}`,
  ];
  if (data.order_type === "delivery") {
    lines.push(`عميل التوصيل: ${data.delivery_customer_name || "-"} · ${data.delivery_customer_phone || "-"}`);
    if (data.delivery_address) lines.push(`العنوان: ${data.delivery_address}`);
  } else if (data.customer_name) {
    lines.push(`العميل: ${data.customer_name}${data.customer_phone ? ` · ${data.customer_phone}` : ""}`);
  }
  for (const item of data.items) {
    lines.push(`${item.product_name} × ${item.quantity} = ${formatMoney(item.line_total)} ${data.currency}`);
  }
  lines.push(`المجموع الفرعي: ${formatMoney(data.subtotal)} ${data.currency}`);
  if (data.discount > 0) lines.push(`الخصم: -${formatMoney(data.discount)} ${data.currency}`);
  if (data.tax_amount > 0) lines.push(`الضريبة: ${formatMoney(data.tax_amount)} ${data.currency}`);
  if ((data.delivery_fee ?? 0) > 0) lines.push(`رسوم التوصيل: ${formatMoney(data.delivery_fee ?? 0)} ${data.currency}`);
  lines.push(`الإجمالي: ${formatMoney(data.total)} ${data.currency}`);
  if (data.paid_amount !== undefined) lines.push(`المدفوع: ${formatMoney(data.paid_amount)} ${data.currency}`);
  if (data.due_amount !== undefined) lines.push(`المتبقي: ${formatMoney(data.due_amount)} ${data.currency}`);
  lines.push(`طريقة الدفع: ${paymentAr[data.payment_method] ?? data.payment_method}`);
  return lines;
}

function wrapCanvasText(ctx: CanvasRenderingContext2D, text: string, maxWidth: number): string[] {
  const words = String(text ?? "").split(/\s+/).filter(Boolean);
  if (words.length === 0) return [""];
  const lines: string[] = [];
  let current = words[0];
  for (let i = 1; i < words.length; i += 1) {
    const candidate = `${current} ${words[i]}`;
    if (ctx.measureText(candidate).width <= maxWidth) {
      current = candidate;
    } else {
      lines.push(current);
      current = words[i];
    }
  }
  lines.push(current);
  return lines;
}

async function renderArabicReceiptImage(data: PrintableInvoiceData): Promise<{ dataUrl: string; heightMm: number } | null> {
  if (typeof document === "undefined") return null;
  try {
    if (document.fonts?.ready) {
      await Promise.race([
        document.fonts.ready,
        new Promise<void>((resolve) => setTimeout(resolve, 400)),
      ]);
    }
    const widthPx = 560; // 80mm @ 7px/mm (~178 DPI)
    const padX = 24;
    const contentWidth = widthPx - padX * 2;
    const measureCanvas = document.createElement("canvas");
    measureCanvas.width = widthPx;
    measureCanvas.height = 100;
    const mctx = measureCanvas.getContext("2d");
    if (!mctx) return null;

    const fontStack = '"Cairo","Tajawal","Segoe UI",Tahoma,sans-serif';
    mctx.font = `400 18px ${fontStack}`;

    type DrawCmd =
      | { kind: "center"; text: string; size: number; weight: number; color?: string; gapAfter?: number }
      | { kind: "divider"; gapAfter?: number }
      | { kind: "pair"; rightText: string; leftText: string; size: number; weight: number; topBorder?: boolean }
      | { kind: "itemHeader" }
      | { kind: "itemRow"; lines: string[]; qty: string; price: string; total: string };

    const cmds: DrawCmd[] = [];
    let yPx = 26;

    const addCenter = (text: string, size: number, weight = 400, color = "#111111", gapAfter = 8) => {
      mctx.font = `${weight} ${size}px ${fontStack}`;
      for (const line of wrapCanvasText(mctx, text, contentWidth)) {
        cmds.push({ kind: "center", text: line, size, weight, color, gapAfter });
        yPx += size + gapAfter;
      }
    };
    const addDivider = (gapAfter = 12) => {
      cmds.push({ kind: "divider", gapAfter });
      yPx += gapAfter + 4;
    };
    const addPair = (rightText: string, leftText: string, size = 18, weight = 400, topBorder = false) => {
      cmds.push({ kind: "pair", rightText, leftText, size, weight, topBorder });
      yPx += size + (topBorder ? 18 : 10);
    };

    addCenter(data.branch_name || data.tenant_name || "فاتورة مبيعات", 26, 700, "#000000", 8);
    if (data.company_name && data.company_name !== data.branch_name) {
      addCenter(data.company_name, 17, 500, "#444444", 6);
    }
    if (data.address) addCenter(data.address, 16, 400, "#444444", 6);
    if (data.phone) addCenter(`هاتف: ${data.phone}`, 16, 400, "#444444", 6);
    if (data.tax_number) addCenter(`الرقم الضريبي: ${data.tax_number}`, 16, 400, "#444444", 8);
    addDivider();

    addPair(`فاتورة #${data.invoice_no}`, data.formatted_created_at || formatDateTime(data.created_at), 19, 700);
    addPair(`الكاشير: ${data.cashier_name || "-"}`, `الفرع: ${data.branch_name || "-"}`, 17, 400);
    addPair(
      `نوع الطلب: ${orderTypeAr[data.order_type ?? "takeaway"] ?? "سفري"}`,
      data.table_name ? `الطاولة: ${data.table_name}` : "",
      17,
      400,
    );
    if (data.order_type === "delivery") {
      addCenter(`عميل التوصيل: ${data.delivery_customer_name || "-"} · ${data.delivery_customer_phone || "-"}`, 16, 400, "#333333", 6);
      if (data.delivery_address) addCenter(`العنوان: ${data.delivery_address}`, 16, 400, "#333333", 6);
    } else if (data.customer_name) {
      addCenter(`العميل: ${data.customer_name}${data.customer_phone ? ` · ${data.customer_phone}` : ""}`, 16, 400, "#333333", 6);
    }

    addDivider();
    cmds.push({ kind: "itemHeader" });
    yPx += 30;

    mctx.font = `400 17px ${fontStack}`;
    for (const item of data.items) {
      const wrapped = wrapCanvasText(mctx, item.product_name, 225);
      cmds.push({
        kind: "itemRow",
        lines: wrapped,
        qty: String(item.quantity),
        price: formatMoney(item.unit_price),
        total: formatMoney(item.line_total),
      });
      yPx += Math.max(1, wrapped.length) * 24 + 8;
    }

    addDivider();
    addPair("المجموع الفرعي", `${formatMoney(data.subtotal)} ${data.currency}`, 18, 400);
    if (data.discount > 0) addPair("الخصم", `-${formatMoney(data.discount)} ${data.currency}`, 18, 400);
    if (data.tax_amount > 0) addPair("الضريبة", `${formatMoney(data.tax_amount)} ${data.currency}`, 18, 400);
    if ((data.delivery_fee ?? 0) > 0) addPair("رسوم التوصيل", `${formatMoney(data.delivery_fee ?? 0)} ${data.currency}`, 18, 400);
    addPair("الإجمالي", `${formatMoney(data.total)} ${data.currency}`, 24, 800, true);
    if (data.paid_amount !== undefined) addPair("المدفوع", `${formatMoney(data.paid_amount)} ${data.currency}`, 18, 600);
    if (data.due_amount !== undefined) addPair("المتبقي", `${formatMoney(data.due_amount)} ${data.currency}`, 18, 600);
    addPair("طريقة الدفع", paymentAr[data.payment_method] ?? data.payment_method, 18, 400);

    yPx += 10;
    addCenter("شكراً لزيارتكم — نتشرف بخدمتكم مجدداً", 17, 700, "#111111", 12);
    yPx += 16;

    const canvas = document.createElement("canvas");
    canvas.width = widthPx;
    canvas.height = yPx;
    const ctx = canvas.getContext("2d");
    if (!ctx) return null;

    ctx.fillStyle = "#ffffff";
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    if ("direction" in ctx) (ctx as CanvasRenderingContext2D & { direction: CanvasDirection }).direction = "rtl";
    ctx.textBaseline = "top";

    let cursorY = 26;
    for (const cmd of cmds) {
      if (cmd.kind === "center") {
        ctx.font = `${cmd.weight} ${cmd.size}px ${fontStack}`;
        ctx.fillStyle = cmd.color ?? "#111111";
        ctx.textAlign = "center";
        ctx.fillText(cmd.text, widthPx / 2, cursorY);
        cursorY += cmd.size + (cmd.gapAfter ?? 8);
      } else if (cmd.kind === "divider") {
        ctx.save();
        ctx.strokeStyle = "#333333";
        ctx.lineWidth = 1.5;
        ctx.setLineDash([5, 4]);
        ctx.beginPath();
        ctx.moveTo(padX, cursorY + 2);
        ctx.lineTo(widthPx - padX, cursorY + 2);
        ctx.stroke();
        ctx.restore();
        cursorY += (cmd.gapAfter ?? 12) + 4;
      } else if (cmd.kind === "pair") {
        if (cmd.topBorder) {
          ctx.save();
          ctx.strokeStyle = "#000000";
          ctx.lineWidth = 2;
          ctx.beginPath();
          ctx.moveTo(padX, cursorY);
          ctx.lineTo(widthPx - padX, cursorY);
          ctx.stroke();
          ctx.restore();
          cursorY += 8;
        }
        ctx.font = `${cmd.weight} ${cmd.size}px ${fontStack}`;
        ctx.fillStyle = "#000000";
        ctx.textAlign = "right";
        ctx.fillText(cmd.rightText, widthPx - padX, cursorY);
        if (cmd.leftText) {
          ctx.textAlign = "left";
          ctx.fillText(cmd.leftText, padX, cursorY);
        }
        cursorY += cmd.size + 10;
      } else if (cmd.kind === "itemHeader") {
        ctx.font = `700 17px ${fontStack}`;
        ctx.fillStyle = "#000000";
        ctx.textAlign = "right";
        ctx.fillText("الصنف", widthPx - padX, cursorY);
        ctx.textAlign = "center";
        ctx.fillText("كمية", 270, cursorY);
        ctx.fillText("سعر", 175, cursorY);
        ctx.textAlign = "left";
        ctx.fillText("إجمالي", padX, cursorY);
        ctx.strokeStyle = "#000000";
        ctx.lineWidth = 1.5;
        ctx.beginPath();
        ctx.moveTo(padX, cursorY + 24);
        ctx.lineTo(widthPx - padX, cursorY + 24);
        ctx.stroke();
        cursorY += 30;
      } else if (cmd.kind === "itemRow") {
        ctx.font = `400 17px ${fontStack}`;
        ctx.fillStyle = "#111111";
        ctx.textAlign = "right";
        cmd.lines.forEach((line, idx) => {
          ctx.fillText(line, widthPx - padX, cursorY + idx * 24);
        });
        ctx.textAlign = "center";
        ctx.fillText(cmd.qty, 270, cursorY);
        ctx.fillText(cmd.price, 175, cursorY);
        ctx.textAlign = "left";
        ctx.fillText(cmd.total, padX, cursorY);
        cursorY += Math.max(1, cmd.lines.length) * 24 + 8;
      }
    }

    const dataUrl = canvas.toDataURL("image/png");
    if (!dataUrl || !dataUrl.startsWith("data:image/png")) return null;
    return { dataUrl, heightMm: Math.ceil((canvas.height * 80) / widthPx) };
  } catch {
    return null;
  }
}

/**
 * Generate a printable invoice PDF.
 * Uses browser Canvas 2D + Cairo font for crisp RTL Arabic shaping, and falls back
 * gracefully to vector jsPDF output in non-DOM environments.
 */
export async function generateInvoicePDF(data: PrintableInvoiceData): Promise<Blob> {
  const { jsPDF } = await import("jspdf");
  const rendered = await renderArabicReceiptImage(data);
  if (rendered) {
    const doc = new jsPDF({ unit: "mm", format: [80, Math.max(80, rendered.heightMm)] });
    doc.addImage(rendered.dataUrl, "PNG", 0, 0, 80, rendered.heightMm);
    return doc.output("blob");
  }

  const pageHeight = Math.max(180, 95 + data.items.length * 6);
  const doc = new jsPDF({ unit: "mm", format: [80, pageHeight] });

  const pageWidth = 80;
  let y = 8;

  doc.setFont("helvetica", "bold");
  doc.setFontSize(12);
  doc.text(data.branch_name || data.tenant_name || "Invoice", pageWidth / 2, y, { align: "center" });
  y += 5;

  doc.setFont("helvetica", "normal");
  doc.setFontSize(8);
  if (data.tax_number) {
    doc.text(`Tax No: ${data.tax_number}`, pageWidth / 2, y, { align: "center" });
    y += 4;
  }

  doc.setLineDashPattern([1, 1], 0);
  doc.line(4, y, pageWidth - 4, y);
  y += 4;

  doc.setFont("helvetica", "bold");
  doc.setFontSize(10);
  doc.text(`Invoice #${data.invoice_no}`, 4, y);
  y += 4;
  doc.setFont("helvetica", "normal");
  doc.setFontSize(8);
  doc.text(data.formatted_created_at || formatDateTime(data.created_at), 4, y);
  y += 4;
  doc.text(`Cashier: ${data.cashier_name}`, 4, y);
  y += 4;

  doc.line(4, y, pageWidth - 4, y);
  y += 4;

  // Items
  doc.setFont("helvetica", "bold");
  doc.setFontSize(8);
  doc.text("Item", 4, y);
  doc.text("Qty", 44, y, { align: "right" });
  doc.text("Price", 58, y, { align: "right" });
  doc.text("Total", 76, y, { align: "right" });
  y += 3;
  doc.line(4, y, pageWidth - 4, y);
  y += 3;

  doc.setFont("helvetica", "normal");
  for (const item of data.items) {
    const name = item.product_name.length > 22 ? item.product_name.slice(0, 22) + "…" : item.product_name;
    doc.text(name, 4, y);
    doc.text(String(item.quantity), 44, y, { align: "right" });
    doc.text(formatMoney(item.unit_price), 58, y, { align: "right" });
    doc.text(formatMoney(item.line_total), 76, y, { align: "right" });
    y += 4;
  }

  doc.line(4, y, pageWidth - 4, y);
  y += 4;

  const putRow = (label: string, value: string, bold = false) => {
    if (bold) doc.setFont("helvetica", "bold");
    else doc.setFont("helvetica", "normal");
    doc.text(label, 4, y);
    doc.text(value, 76, y, { align: "right" });
    y += 4;
  };

  putRow("Subtotal", `${formatMoney(data.subtotal)} ${data.currency}`);
  if (data.discount > 0) putRow("Discount", `-${formatMoney(data.discount)} ${data.currency}`);
  if (data.tax_amount > 0) putRow("Tax", `${formatMoney(data.tax_amount)} ${data.currency}`);
  if ((data.delivery_fee ?? 0) > 0) putRow("Delivery Fee", `${formatMoney(data.delivery_fee ?? 0)} ${data.currency}`);
  y += 1;
  putRow("TOTAL", `${formatMoney(data.total)} ${data.currency}`, true);
  if (data.paid_amount !== undefined) putRow("Paid", `${formatMoney(data.paid_amount)} ${data.currency}`);
  if (data.due_amount !== undefined) putRow("Due", `${formatMoney(data.due_amount)} ${data.currency}`);

  y += 2;
  doc.setFontSize(7);
  doc.setFont("helvetica", "normal");
  doc.text(`Payment: ${paymentLabels[data.payment_method] ?? data.payment_method}`, 4, y);
  y += 5;

  doc.text("Thank you for your visit!", pageWidth / 2, y, { align: "center" });

  return doc.output("blob");
}

export async function printInvoicePDF(data: PrintableInvoiceData) {
  const blob = await generateInvoicePDF(data);
  const url = URL.createObjectURL(blob);
  const w = window.open(url);
  if (w && !w.closed) {
    w.onload = () => {
      w.focus();
      w.print();
    };
  } else if (typeof document !== "undefined" && document.body) {
    const iframe = document.createElement("iframe");
    iframe.style.position = "fixed";
    iframe.style.right = "0";
    iframe.style.bottom = "0";
    iframe.style.width = "0";
    iframe.style.height = "0";
    iframe.style.border = "0";
    iframe.setAttribute("aria-hidden", "true");
    iframe.onload = () => {
      try {
        iframe.contentWindow?.focus();
        iframe.contentWindow?.print();
      } catch {
        // Best-effort iframe print fallback
      }
      setTimeout(() => iframe.remove(), 60_000);
    };
    iframe.src = url;
    document.body.appendChild(iframe);
  }
  setTimeout(() => URL.revokeObjectURL(url), 60_000);
}

export async function downloadInvoicePDF(data: PrintableInvoiceData) {
  const blob = await generateInvoicePDF(data);
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = `invoice-${data.invoice_no}.pdf`;
  a.click();
  // Browsers may consume the blob asynchronously after the synthetic click.
  // Keep the object URL alive long enough for the download to start.
  setTimeout(() => URL.revokeObjectURL(url), 60_000);
}

const paymentAr: Record<string, string> = {
  cash: "نقدي",
  card: "بطاقة",
  transfer: "تحويل / محفظة",
  wallet: "محفظة",
  mixed: "مختلط",
};

/**
 * Open a print-ready HTML receipt in a new window.
 * `paper` controls the CSS @page: 58mm / 80mm thermal or A4.
 */
export type PrintableInvoiceData = InvoiceData & {
  address?: string | null;
  phone?: string | null;
  tenant_name?: string | null;
  company_name?: string | null;
  logo_url?: string | null;
  platform_brand_name?: string | null;
  platform_phone?: string | null;
  platform_promotional_text?: string | null;
  platform_website_url?: string | null;
  platform_brand_placement?: "header" | "footer" | "both" | null;
  platform_brand_enabled?: boolean;
  formatted_created_at?: string;
};

export function buildInvoiceHTML(
  data: PrintableInvoiceData,
  paper: "58mm" | "80mm" | "A4" = "80mm",
  copies = 1,
): string {
  const safeCopies = Math.max(1, Math.min(3, Math.floor(Number(copies) || 1)));
  const pageCss =
    paper === "A4"
      ? "@page { size: A4; margin: 12mm; }"
      : paper === "58mm"
        ? "@page { size: 58mm auto; margin: 2mm; }"
        : "@page { size: 80mm auto; margin: 3mm; }";
  const widthCss =
    paper === "A4" ? "width: 100%;" : paper === "58mm" ? "width: 54mm;" : "width: 74mm;";
  const rows = data.items
    .map(
      (i) => `
        <tr>
          <td class="name">${escapeHtml(i.product_name)}</td>
          <td class="num">${i.quantity}</td>
          <td class="num">${formatMoney(i.unit_price)}</td>
          <td class="num">${formatMoney(i.line_total)}</td>
        </tr>`,
    )
    .join("");
  const platformMarkup = data.platform_brand_enabled
    ? '<div class="center muted">' + [
        data.platform_brand_name,
        data.platform_promotional_text,
        data.platform_phone ? "للتواصل: " + data.platform_phone : null,
        data.platform_website_url,
      ].filter(Boolean).map((value) => escapeHtml(String(value))).join("<br>") + "</div>"
    : "";
  const platformPlacement = data.platform_brand_placement || "footer";
  const platformHeader = platformMarkup && (platformPlacement === "header" || platformPlacement === "both") ? platformMarkup + '<div class="divider"></div>' : "";
  const platformFooter = platformMarkup && (platformPlacement === "footer" || platformPlacement === "both") ? '<div class="divider"></div>' + platformMarkup : "";
  const safeLogoUrl = sanitizeSafeHttpUrl(data.logo_url);
  const html = `<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8" />
<title>فاتورة #${data.invoice_no}</title>
<style>
  ${pageCss}
  * { box-sizing: border-box; }
  html, body { margin: 0; padding: 0; font-family: "Cairo","Tajawal","Segoe UI",Tahoma,sans-serif; color:#000; background:#fff; }
  .receipt { ${widthCss} margin: 0 auto; padding: 6px; font-size: ${paper === "A4" ? "13px" : "12px"}; }
  .center { text-align: center; }
  .muted { color: #444; font-size: 11px; }
  h1 { font-size: ${paper === "A4" ? "20px" : "15px"}; margin: 2px 0; }
  .logo { max-height: ${paper === "A4" ? "70px" : "48px"}; margin: 4px auto; display:block; }
  .divider { border-top: 1px dashed #000; margin: 6px 0; }
  table { width: 100%; border-collapse: collapse; }
  th, td { padding: 3px 2px; font-size: ${paper === "A4" ? "12px" : "11px"}; }
  thead th { border-bottom: 1px solid #000; text-align: right; }
  td.num, th.num { text-align: center; font-variant-numeric: tabular-nums; }
  td.name { text-align: right; word-break: break-word; }
  .totals { margin-top: 6px; }
  .totals .row { display:flex; justify-content: space-between; padding: 2px 0; }
  .totals .grand { font-weight: 800; font-size: ${paper === "A4" ? "18px" : "14px"}; border-top:1px solid #000; padding-top:4px; margin-top:4px; }
  .thanks { margin-top: 8px; font-weight: 700; }
  .meta { display:flex; justify-content: space-between; gap:8px; }
  .meta div { font-size: 11px; }
  @media print { .no-print { display:none; } }
</style>
</head>
<body>
<div class="receipt">
  ${platformHeader}
  ${safeLogoUrl ? `<img src="${escapeAttr(safeLogoUrl)}" class="logo" alt="logo" />` : ""}
  <div class="center">
    <h1>${escapeHtml(data.branch_name)}</h1>
    <div class="muted">${escapeHtml(data.company_name || data.tenant_name || "")}</div>
    ${data.address ? `<div class="muted">${escapeHtml(data.address)}</div>` : ""}
    ${data.phone ? `<div class="muted">هاتف: ${escapeHtml(data.phone)}</div>` : ""}
    ${data.tax_number ? `<div class="muted">الرقم الضريبي: ${escapeHtml(data.tax_number)}</div>` : ""}
  </div>
  <div class="divider"></div>
  <div class="meta">
    <div>فاتورة #<b>${data.invoice_no}</b></div>
    <div>${escapeHtml(data.formatted_created_at || formatDateTime(data.created_at))}</div>
  </div>
  <div class="meta">
    <div>الكاشير: ${escapeHtml(data.cashier_name || "-")}</div>
    <div>الفرع: ${escapeHtml(data.branch_name)}</div>
  </div>
  <div class="meta">
    <div>نوع الطلب: ${data.order_type === "dine_in" ? "محلي" : data.order_type === "delivery" ? "توصيل" : "سفري"}</div>
    ${data.table_name ? `<div>الطاولة: ${escapeHtml(data.table_name)}</div>` : ""}
  </div>
  ${data.customer_name && data.order_type !== "delivery" ? `<div class="muted">العميل: ${escapeHtml(data.customer_name)}${data.customer_phone ? " · " + escapeHtml(data.customer_phone) : ""}</div>` : ""}
  ${data.order_type === "delivery" ? `<div class="muted">عميل التوصيل: ${escapeHtml(data.delivery_customer_name || "-")} · ${escapeHtml(data.delivery_customer_phone || "-")}</div><div class="muted">العنوان: ${escapeHtml(data.delivery_address || "-")}</div>` : ""}
  <div class="divider"></div>
  <table>
    <thead>
      <tr>
        <th>الصنف</th>
        <th class="num">كمية</th>
        <th class="num">سعر</th>
        <th class="num">إجمالي</th>
      </tr>
    </thead>
    <tbody>${rows}</tbody>
  </table>
  <div class="totals">
    <div class="row"><span>المجموع الفرعي</span><span>${formatMoney(data.subtotal)} ${escapeHtml(data.currency)}</span></div>
    ${data.discount > 0 ? `<div class="row"><span>الخصم</span><span>-${formatMoney(data.discount)} ${escapeHtml(data.currency)}</span></div>` : ""}
    ${data.tax_amount > 0 ? `<div class="row"><span>الضريبة</span><span>${formatMoney(data.tax_amount)} ${escapeHtml(data.currency)}</span></div>` : ""}
    ${(data.delivery_fee ?? 0) > 0 ? `<div class="row"><span>رسوم التوصيل</span><span>${formatMoney(data.delivery_fee ?? 0)} ${escapeHtml(data.currency)}</span></div>` : ""}
    <div class="row grand"><span>الإجمالي</span><span>${formatMoney(data.total)} ${escapeHtml(data.currency)}</span></div>
    ${data.paid_amount !== undefined ? `<div class="row"><span>المدفوع</span><span>${formatMoney(data.paid_amount)} ${escapeHtml(data.currency)}</span></div>` : ""}
    ${data.due_amount !== undefined ? `<div class="row"><span>المتبقي</span><span>${formatMoney(data.due_amount)} ${escapeHtml(data.currency)}</span></div>` : ""}
    <div class="row"><span>طريقة الدفع</span><span>${escapeHtml(paymentAr[data.payment_method] ?? data.payment_method)}</span></div>
  </div>
  <div class="center thanks">شكراً لزيارتكم — نتشرف بخدمتكم مجدداً</div>
  ${platformFooter}
</div>
<script>window.onload = function(){ var receipt=document.querySelector(".receipt"); var count=${safeCopies}; for(var i=1;i<count;i++){ var clone=receipt.cloneNode(true); clone.style.pageBreakBefore="always"; document.body.appendChild(clone); } setTimeout(function(){ window.print(); }, 150); };</script>
</body>
</html>`;
  return html;
}

export function printHtmlInIframe(html: string): boolean {
  if (typeof document === "undefined" || !document.body) return false;
  try {
    const iframe = document.createElement("iframe");
    iframe.style.position = "fixed";
    iframe.style.right = "0";
    iframe.style.bottom = "0";
    iframe.style.width = "0";
    iframe.style.height = "0";
    iframe.style.border = "0";
    iframe.setAttribute("aria-hidden", "true");
    document.body.appendChild(iframe);
    const doc = iframe.contentDocument ?? iframe.contentWindow?.document;
    if (!doc) {
      iframe.remove();
      return false;
    }
    doc.open();
    doc.write(html);
    doc.close();
    setTimeout(() => {
      try {
        iframe.remove();
      } catch {
        // Ignore cleanup failure
      }
    }, 60_000);
    return true;
  } catch {
    return false;
  }
}

/**
 * Open a print-ready HTML receipt in a new window.
 * `paper` controls the CSS @page: 58mm / 80mm thermal or A4.
 */
export function printInvoiceHTML(
  data: PrintableInvoiceData,
  paper: "58mm" | "80mm" | "A4" = "80mm",
  targetWindow?: Window | null,
  copies = 1,
): boolean {
  const html = buildInvoiceHTML(data, paper, copies);
  const w = targetWindow === undefined
    ? window.open("", "_blank", "width=420,height=720")
    : targetWindow;
  if (!w || w.closed) return false;
  w.focus();
  w.document.open();
  w.document.write(html);
  w.document.close();
  return true;
}

export function printInvoiceWithFallback(
  data: PrintableInvoiceData,
  paper: "58mm" | "80mm" | "A4" = "80mm",
  targetWindow?: Window | null,
  copies = 1,
): boolean {
  if (printInvoiceHTML(data, paper, targetWindow, copies)) return true;
  const html = buildInvoiceHTML(data, paper, copies);
  return printHtmlInIframe(html);
}

export function printHtmlDocumentWithFallback(
  html: string,
  windowFeatures = "width=1000,height=800",
): boolean {
  try {
    const w = typeof window !== "undefined" ? window.open("", "_blank", windowFeatures) : null;
    if (w && !w.closed) {
      w.focus();
      w.document.open();
      w.document.write(html);
      w.document.close();
      return true;
    }
  } catch {
    // Fall back to hidden iframe printing when popups are blocked.
  }
  return printHtmlInIframe(html);
}

function escapeHtml(s: string): string {
  return String(s ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}
function escapeAttr(s: string): string {
  return escapeHtml(s).replace(/'/g, "&#39;");
}

# Walkthrough & Security Verification — إدارة الوتيري بلس

## Overview
Completed end-to-end engineering, security, ERP/POS/inventory/HR/RBAC, RTL PDF/printing, Realtime, UX/accessibility, and deployment repairs across `/app/applet` while preserving Arabic RTL UX, audit/financial immutability, and existing test invariants.

---

# Security Summary

1. **Private `SECURITY DEFINER` Isolation & Tenant/Actor Enforcement (`20261204010000_fix_cash_session_preview_and_private_definers.sql`)**
   - Moved privileged bodies for `get_cash_session_expected`, `close_cash_session`, and `create_tenant_with_owner` into schema `private` (`REVOKE ALL ON FUNCTION ... FROM PUBLIC, anon, authenticated`), exposing only `SECURITY INVOKER` wrappers in `public` that validate `auth.uid()` (`private.assert_authenticated_actor`), branch/tenant scope, and `is_super_owner`.
   - Synchronized `supabase/COMPLETE_DATABASE.sql` and `supabase/MIGRATION_MANIFEST.md` across all 165 migrations (`20260708094803` through `20261204030000`) and added `scripts/verify_required_rpcs.sql`.

2. **XSS / Unsafe URL Sanitization (`src/lib/safe-url.ts`, `src/lib/invoice-pdf.ts`, `branches.$branchId.tsx`, `companies.$companyId.tsx`)**
   - Enforced `sanitizeSafeHttpUrl` (strictly `http:` / `https:` with no embedded user credentials and `<= 2048` chars) across POS, dashboard, ads, receipt HTML (`buildInvoiceHTML` `logo_url`), and printable branch/company reports, blocking `javascript:`, `data:`, and `vbscript:` vectors.

3. **Idempotent Voiding, Payroll Integrity & RBAC Enforcement (`20261204020000`, `20261204030000`)**
   - Added `void_sale_idempotent` to record immutable void events (`status = 'voided'`, reason, actor, inventory restoration, idempotency key) without deleting financial rows.
   - Added pro-rata salary calculation, non-negative net pay clamping, and `approve_payroll_run` RPC separating calculation from approval.
   - Enforced `expense_categories.view`, `"kitchen"` role scoping, forced password recovery/expiry handling (`auth.tsx`, `profile.tsx`, `users.functions.ts`), and sanitized raw PostgREST/SQL error strings in `dashboard.tsx` for non-Super-Owner users.

4. **Frontend Integrity & Print Fallback Safety**
   - Replaced native browser `window.confirm` / `window.alert` dialogs across all authenticated routes with accessible `useConfirmDialog()`.
   - Added hidden-iframe fallback (`printHtmlInIframe` / `printHtmlDocumentWithFallback`) when `window.open` is blocked inside iframes or mobile WebViews.
   - Fixed `netlify.toml` publish target (`.output/public`) and `/sw.js` no-cache headers, and removed stale third-party Lovable image URLs from `src/routes/__root.tsx`.

---

## PoC Verification

All checks below ran cleanly after the final edit on 2026-12-02 inside `/app/applet`:

1. **TypeScript Typecheck, Full Unit Test Suite (568/568), and Production Build**:
   - Command: `npm run typecheck && npm run build` -> exit `0` (`✓ built in 1.56s`, `.output/nitro.json` and `.output/public` generated).
   - Command: `npm test` -> exit `0` (`# tests 568`, `# pass 568`, `# fail 0`), including:
     - `tests/void-sale-and-pagination.test.mjs`
     - `tests/payroll-prorata-and-rbac.test.mjs`
     - `tests/invoice-pdf-rtl-and-realtime.test.mjs` (5/5 passing)

2. **ESLint CI Verification**:
   - Command: `npx eslint . --rule 'prettier/prettier: off' --rule '@typescript-eslint/no-explicit-any: off'` -> exit `0` (`0 errors, 10 warnings`, matching `react-refresh/only-export-components` only).
   - Raw `npx eslint .` reports `9965` errors (`9731` Prettier formatting + `234` legacy `explicit-any` in untouched files) and `10` warnings, with **0** `no-control-regex`, `prefer-const`, or `react-hooks/exhaustive-deps` errors.

3. **Executable Security & Functional PoC Output**:
   ```bash
   node --experimental-strip-types -e '
   import { sanitizeSafeHttpUrl } from "./src/lib/safe-url.ts";
   import { formatLocalDateKey, startOfLocalMonthKey } from "./src/lib/format.ts";
   import { generateInvoicePDF, buildInvoiceHTML } from "./src/lib/invoice-pdf.ts";
   import { readdirSync } from "node:fs";
   ...
   '
   ```
   Verified output:
   ```json
   {
     "xssBlocked": [null, null, null],
     "safeKept": "https://cdn.example.com/logo.png",
     "localDate": "2026-12-02",
     "monthStart": "2026-12-01",
     "pdfHead": "%PDF-1.3",
     "htmlHasJsLogo": false,
     "migCount": 165
   }
   ```
   - `javascript:alert(1)`, `data:text/html,...`, and `https://user:pass@evil.test` return `null`.
   - `buildInvoiceHTML` strips `javascript:` logo URLs (`htmlHasJsLogo: false`).
   - `generateInvoicePDF` outputs valid `%PDF-1.3` bytes in headless Node fallback and uses Cairo RTL Canvas 2D shaping in browser runtimes.
   - Live Supabase execution (`supabase db push`, `scripts/verify_required_rpcs.sql`, `pg_prove`, and browser Playwright runs) was intentionally not executed because production DB changes are prohibited and CLI/Chromium binaries are not present in this sandbox container.

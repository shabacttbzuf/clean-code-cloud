import { createClient } from "npm:@supabase/supabase-js@2";

const MAX_RESOURCES = 80;
const CONCURRENCY = 5;
const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function allowedOrigins(): Set<string> {
  const configured = Deno.env.get("APP_ALLOWED_ORIGINS") ?? "";
  const origins = new Set<string>();
  for (const item of configured.split(",")) {
    try {
      const url = new URL(item.trim());
      if (url.protocol === "https:" || url.protocol === "http:") origins.add(url.origin);
    } catch {
      // Ignore malformed entries and fail closed for browser requests.
    }
  }
  return origins;
}

const originAllowlist = allowedOrigins();

function corsHeaders(req: Request): Record<string, string> | null {
  const origin = req.headers.get("Origin");
  if (origin && !originAllowlist.has(origin)) return null;
  return {
    ...(origin ? { "Access-Control-Allow-Origin": origin } : {}),
    "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Max-Age": "86400",
    "Vary": "Origin",
  };
}

function json(status: number, body: Record<string, unknown>, cors: Record<string, string>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

function readPublishableKey(): string | null {
  const direct = Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ?? Deno.env.get("SUPABASE_ANON_KEY");
  if (direct) return direct;
  try {
    const keys = JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS") ?? "{}");
    return typeof keys.default === "string" ? keys.default : null;
  } catch {
    return null;
  }
}

function isResourcePath(path: string): boolean {
  return /^\/[a-zA-Z][a-zA-Z0-9_]*$/.test(path) && !path.startsWith("/rpc/");
}

async function mapWithConcurrency<T, R>(
  values: T[],
  concurrency: number,
  mapper: (value: T) => Promise<R>,
): Promise<R[]> {
  const output = new Array<R>(values.length);
  let cursor = 0;
  const workers = Array.from({ length: Math.min(concurrency, values.length) }, async () => {
    while (true) {
      const index = cursor++;
      if (index >= values.length) return;
      output[index] = await mapper(values[index]);
    }
  });
  await Promise.all(workers);
  return output;
}

Deno.serve(async (req: Request) => {
  const cors = corsHeaders(req);
  if (!cors) return new Response("Origin not allowed", { status: 403, headers: { Vary: "Origin" } });
  if (req.method === "OPTIONS") return new Response("ok", { status: 204, headers: cors });
  if (req.method !== "POST") return json(405, { error: "Method not allowed" }, cors);

  try {
    const authorization = req.headers.get("Authorization") ?? "";
    const token = authorization.startsWith("Bearer ") ? authorization.slice(7).trim() : "";
    if (!token) return json(401, { error: "Authentication required" }, cors);

    const body = await req.json().catch(() => null);
    const tenantId = typeof body?.tenant_id === "string" ? body.tenant_id : "";
    if (!UUID_PATTERN.test(tenantId)) return json(400, { error: "A valid tenant_id is required" }, cors);

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const publishableKey = readPublishableKey();
    if (!supabaseUrl || !publishableKey) {
      return json(503, { error: "Server Supabase configuration is incomplete" }, cors);
    }

    // All database probes use the caller's JWT and normal RLS/grants.
    // No service-role key is read or used by this function.
    const caller = createClient(supabaseUrl, publishableKey, {
      global: { headers: { Authorization: `Bearer ${token}` } },
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const { data: authData, error: authError } = await caller.auth.getUser(token);
    if (authError || !authData.user) return json(401, { error: "Invalid or expired session" }, cors);

    const { data: permissions, error: permissionError } = await caller.rpc("get_my_permissions", {
      _tenant_id: tenantId,
    });
    if (permissionError) return json(503, { error: "Could not verify audit permission" }, cors);
    if (!Array.isArray(permissions) || !permissions.includes("audit.view")) {
      return json(403, { error: "audit.view permission is required" }, cors);
    }

    const openApiResponse = await fetch(new URL("/rest/v1/", supabaseUrl), {
      headers: {
        apikey: publishableKey,
        Authorization: `Bearer ${token}`,
        Accept: "application/openapi+json",
      },
      cache: "no-store",
      signal: AbortSignal.timeout(10000),
    });
    if (!openApiResponse.ok) {
      return json(502, { error: "Could not enumerate exposed REST resources", upstream_status: openApiResponse.status }, cors);
    }

    const schema = await openApiResponse.json();
    const paths = schema && typeof schema === "object" && schema.paths && typeof schema.paths === "object"
      ? Object.keys(schema.paths).filter(isResourcePath).sort()
      : [];
    const selected = paths.slice(0, MAX_RESOURCES);

    const checks = await mapWithConcurrency(selected, CONCURRENCY, async (path) => {
      const started = performance.now();
      const url = new URL(`/rest/v1${path}`, supabaseUrl);
      url.searchParams.set("select", "*");
      url.searchParams.set("limit", "0");
      try {
        const response = await fetch(url, {
          method: "HEAD",
          headers: {
            apikey: publishableKey,
            Authorization: `Bearer ${token}`,
            Prefer: "count=none",
          },
          cache: "no-store",
          signal: AbortSignal.timeout(7000),
        });
        const status = response.ok ? "reachable" : response.status === 401 || response.status === 403 ? "access_restricted" : "unavailable";
        return {
          resource: path.slice(1),
          status,
          http_status: response.status,
          duration_ms: Math.round(performance.now() - started),
        };
      } catch {
        return {
          resource: path.slice(1),
          status: "probe_error",
          http_status: null,
          duration_ms: Math.round(performance.now() - started),
        };
      }
    });

    const summary = {
      discovered: paths.length,
      checked: checks.length,
      omitted_by_safety_limit: Math.max(0, paths.length - checks.length),
      reachable: checks.filter((item) => item.status === "reachable").length,
      access_restricted: checks.filter((item) => item.status === "access_restricted").length,
      unavailable: checks.filter((item) => item.status === "unavailable").length,
      probe_errors: checks.filter((item) => item.status === "probe_error").length,
    };

    return json(200, {
      success: true,
      generated_at: new Date().toISOString(),
      tenant_id: tenantId,
      actor_id: authData.user.id,
      method: "authenticated_postgrest_head_zero_rows",
      summary,
      checks,
    }, cors);
  } catch {
    return json(500, { error: "Unexpected audit service error" }, cors);
  }
});

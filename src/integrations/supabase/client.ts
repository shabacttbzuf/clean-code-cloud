import { createClient } from "@supabase/supabase-js";
import type { Database } from "./types";

function createSupabaseFetch(supabaseKey: string): typeof fetch {
  return (input, init) => {
    const headers = new Headers(
      typeof Request !== "undefined" && input instanceof Request ? input.headers : undefined,
    );
    if (init?.headers) {
      new Headers(init.headers).forEach((value, key) => headers.set(key, value));
    }

    if (
      (supabaseKey.startsWith("sb_publishable_") || supabaseKey.startsWith("sb_secret_")) &&
      headers.get("Authorization") === `Bearer ${supabaseKey}`
    ) {
      headers.delete("Authorization");
    }
    headers.set("apikey", supabaseKey);
    return fetch(input, { ...init, headers });
  };
}

function createExplicitErrorQueryBuilder() {
  const notConfiguredError = new Error(
    "Supabase is not configured. Set VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY.",
  );
  const result = { data: null, error: notConfiguredError, count: 0 };
  const promise = Promise.resolve(result);
  const proxy: unknown = new Proxy(promise, {
    get(target, prop) {
      if (prop === "then" || prop === "catch" || prop === "finally") {
        return (...args: unknown[]) =>
          (target[prop as keyof Promise<typeof result>] as (...a: unknown[]) => unknown)(...args);
      }
      if (prop === "single" || prop === "maybeSingle") {
        return () => Promise.resolve({ data: null, error: notConfiguredError });
      }
      return () => proxy;
    },
  });
  return proxy;
}

function createUnconfiguredSupabaseClient(): ReturnType<typeof createClient<Database>> {
  const notConfiguredError = new Error(
    "Supabase is not configured. Set VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY.",
  );

  const mockChannel = {
    on: () => mockChannel,
    subscribe: () => mockChannel,
    unsubscribe: () => Promise.resolve("ok"),
  };

  const unconfiguredClient = {
    auth: {
      getSession: async () => ({ data: { session: null }, error: notConfiguredError }),
      getUser: async () => ({ data: { user: null }, error: notConfiguredError }),
      onAuthStateChange: () => ({ data: { subscription: { unsubscribe: () => {} } } }),
      signInWithPassword: async () => ({
        data: { user: null, session: null },
        error: notConfiguredError,
      }),
      signUp: async () => ({
        data: { user: null, session: null },
        error: notConfiguredError,
      }),
      signOut: async () => ({ error: null }),
    },
    from: () => createExplicitErrorQueryBuilder(),
    rpc: async () => ({ data: null, error: notConfiguredError }),
    functions: {
      invoke: async () => ({ data: null, error: notConfiguredError }),
    },
    channel: () => mockChannel,
    removeChannel: async () => "ok",
    storage: {
      from: () => ({
        upload: async () => ({ data: null, error: notConfiguredError }),
        remove: async () => ({ data: null, error: notConfiguredError }),
        createSignedUrl: async () => ({ data: null, error: notConfiguredError }),
        getPublicUrl: (path: string) => ({ data: { publicUrl: path } }),
      }),
    },
  };

  return unconfiguredClient as unknown as ReturnType<typeof createClient<Database>>;
}

function createSupabaseClient() {
  const url = import.meta.env.VITE_SUPABASE_URL || process.env.SUPABASE_URL;
  const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY || process.env.SUPABASE_PUBLISHABLE_KEY;

  if (!url || !key) {
    const isTestMode = typeof process !== "undefined" && process.env.NODE_ENV === "test";
    if (!isTestMode) {
      console.error(
        "[Supabase] Critical: VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY are missing. Database operations will fail with explicit configuration errors.",
      );
    }
    return createUnconfiguredSupabaseClient();
  }

  return createClient<Database>(url, key, {
    global: { fetch: createSupabaseFetch(key) },
    auth: {
      persistSession: true,
      autoRefreshToken: true,
      detectSessionInUrl: true,
    },
  });
}

let instance: ReturnType<typeof createSupabaseClient> | undefined;

export const supabase = new Proxy({} as ReturnType<typeof createSupabaseClient>, {
  get(_target, property, receiver) {
    instance ??= createSupabaseClient();
    return Reflect.get(instance, property, receiver);
  },
});

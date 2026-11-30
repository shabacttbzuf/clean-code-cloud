const STORAGE_PREFIX = "ras-idempotency-v1";
const MAX_PENDING_REQUESTS_PER_SCOPE = 20;
const memoryPendingRequests = new Map();

function getSessionStorage() {
  if (typeof window === "undefined") return null;
  try {
    return window.sessionStorage;
  } catch {
    return null;
  }
}

function createRequestKey() {
  const cryptoApi = globalThis.crypto;
  if (cryptoApi && typeof cryptoApi.randomUUID === "function") {
    return cryptoApi.randomUUID();
  }

  const bytes = new Uint8Array(16);
  if (cryptoApi && typeof cryptoApi.getRandomValues === "function") {
    cryptoApi.getRandomValues(bytes);
  } else {
    for (let index = 0; index < bytes.length; index += 1) {
      bytes[index] = Math.floor(Math.random() * 256);
    }
  }
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = Array.from(bytes, (value) => value.toString(16).padStart(2, "0"));
  return [
    hex.slice(0, 4).join(""),
    hex.slice(4, 6).join(""),
    hex.slice(6, 8).join(""),
    hex.slice(8, 10).join(""),
    hex.slice(10, 16).join(""),
  ].join("-");
}

function getFingerprint(payload) {
  try {
    return JSON.stringify(payload) ?? "null";
  } catch {
    return String(payload);
  }
}

/**
 * Reuses a pending key for the same payload. Different payloads retain
 * independent pending keys so editing a failed request does not discard
 * the original retry key.
 */
export function getOrCreateIdempotencyKey(scope, payload) {
  const storage = getSessionStorage();
  const storageKey = `${STORAGE_PREFIX}:${scope}`;
  const fingerprint = getFingerprint(payload);

  const memoryKey = `${scope}:${fingerprint}`;
  if (storage) {
    try {
      const parsed = JSON.parse(storage.getItem(storageKey) ?? "{}");
      const entries = parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : {};
      if (typeof entries[fingerprint] === "string") {
        memoryPendingRequests.set(memoryKey, entries[fingerprint]);
        return entries[fingerprint];
      }

      const key = createRequestKey();
      const next = { ...entries, [fingerprint]: key };
      const fingerprints = Object.keys(next);
      while (fingerprints.length > MAX_PENDING_REQUESTS_PER_SCOPE) {
        delete next[fingerprints.shift()];
      }
      storage.setItem(storageKey, JSON.stringify(next));
      memoryPendingRequests.set(memoryKey, key);
      return key;
    } catch {
      // Storage can be unavailable in private browsing or restricted webviews.
    }
  }

  const memoryKeyValue = memoryPendingRequests.get(memoryKey);
  if (memoryKeyValue) return memoryKeyValue;
  const key = createRequestKey();
  memoryPendingRequests.set(memoryKey, key);
  return key;
}

/** Removes only the completed request key, preserving other pending payloads. */
export function clearIdempotencyKey(scope, requestKey) {
  const storage = getSessionStorage();
  if (!requestKey) return;
  for (const [key, value] of memoryPendingRequests.entries()) {
    if (key.startsWith(`${scope}:`) && value === requestKey) memoryPendingRequests.delete(key);
  }
  if (!storage) return;

  const storageKey = `${STORAGE_PREFIX}:${scope}`;
  try {
    const parsed = JSON.parse(storage.getItem(storageKey) ?? "{}");
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return;
    const next = { ...parsed };
    const entry = Object.entries(next).find(([, value]) => value === requestKey);
    if (!entry) return;
    delete next[entry[0]];
    if (Object.keys(next).length === 0) storage.removeItem(storageKey);
    else storage.setItem(storageKey, JSON.stringify(next));
  } catch {
    // Cleanup is best-effort; a stale key is safe because the server verifies
    // the full request fingerprint before returning an existing transaction.
  }
}

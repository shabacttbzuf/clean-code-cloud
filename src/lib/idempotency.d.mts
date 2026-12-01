export function getOrCreateIdempotencyKey(scope: string, payload: unknown): string;
export function clearIdempotencyKey(scope: string, requestKey: string): void;

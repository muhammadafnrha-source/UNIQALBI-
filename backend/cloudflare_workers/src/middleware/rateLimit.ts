// src/middleware/rateLimit.ts
import type { Context, Next } from "hono";
import type { Env } from "../types";
import { Errors } from "../types";

// KV reads are cheap but KV writes have a daily quota. Keep a per-isolate
// counter for burst protection and persist it with waitUntil so a 429 from the
// KV write endpoint can never turn an otherwise valid API call into a failure.
const localCounts = new Map<string, number>();
const localBuckets = new Map<string, number>();

export function rateLimit(opts: { windowSec: number; max: number; keyPrefix?: string }) {
  return async (c: Context<{ Bindings: Env }>, next: Next) => {
    const ip = c.req.header("CF-Connecting-IP") ?? c.req.header("x-forwarded-for") ?? "unknown";
    const user = (c as unknown as { get: (k: string) => { uid?: string } | undefined }).get?.("user");
    const id = user?.uid ?? ip;
    const key = `${opts.keyPrefix ?? "rl"}:${id}`;
    const now = Math.floor(Date.now() / 1000);
    const bucket = Math.floor(now / opts.windowSec);
    const kvKey = `${key}:${bucket}`;

    let kvCount = 0;
    try {
      kvCount = parseInt((await c.env.RATE_LIMIT.get(kvKey)) ?? "0", 10) || 0;
    } catch {
      // KV read failure must not fail closed for every request.
      kvCount = 0;
    }

    const localBucket = localBuckets.get(kvKey) ?? bucket;
    const localCount = localBucket === bucket ? (localCounts.get(kvKey) ?? kvCount) : kvCount;
    const count = Math.max(kvCount, localCount);
    if (count >= opts.max) throw Errors.rateLimited();

    const nextCount = count + 1;
    localBuckets.set(kvKey, bucket);
    localCounts.set(kvKey, nextCount);

    const persisted = c.env.RATE_LIMIT
      .put(kvKey, String(nextCount), { expirationTtl: opts.windowSec + 5 })
      .catch(() => undefined);
    const ctx = (c as unknown as { executionCtx?: { waitUntil?: (p: Promise<unknown>) => void } }).executionCtx;
    if (ctx?.waitUntil) ctx.waitUntil(persisted);
    else await persisted;

    await next();
  };
}

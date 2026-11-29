// src/middleware/rateLimit.ts
import type { Context, Next } from "hono";
import type { Env } from "../types";
import { Errors } from "../types";

export function rateLimit(opts: { windowSec: number; max: number; keyPrefix?: string }) {
  return async (c: Context<{ Bindings: Env }>, next: Next) => {
    const ip = c.req.header("CF-Connecting-IP") ?? c.req.header("x-forwarded-for") ?? "unknown";
    const user = (c as unknown as { get: (k: string) => { uid?: string } | undefined }).get?.("user");
    const id = user?.uid ?? ip;
    const key = `${opts.keyPrefix ?? "rl"}:${id}`;
    const now = Math.floor(Date.now() / 1000);
    const bucket = Math.floor(now / opts.windowSec);
    const kvKey = `${key}:${bucket}`;
    const cur = parseInt((await c.env.RATE_LIMIT.get(kvKey)) ?? "0", 10);
    if (cur >= opts.max) throw Errors.rateLimited();
    await c.env.RATE_LIMIT.put(kvKey, String(cur + 1), { expirationTtl: opts.windowSec + 5 });
    await next();
  };
}

import { describe, expect, it } from "vitest";
import { AppError, Errors } from "../types";
import { rateLimit } from "../middleware/rateLimit";
import { healthRoutes } from "../routes/health";
import type { Env } from "../types";

function fakeKV() {
  const store = new Map<string, string>();
  return {
    store,
    get: async (key: string) => store.get(key) ?? null,
    put: async (key: string, value: string) => {
      store.set(key, value);
    },
  };
}

function fakeContext(ip?: string, uid?: string) {
  const kv = fakeKV();
  const headers: Record<string, string> = ip ? { "CF-Connecting-IP": ip } : {};
  return {
    kv,
    c: {
      req: { header: (name: string) => headers[name] },
      env: { RATE_LIMIT: kv } as unknown as Env,
      get: (key: string) => (key === "user" && uid ? { uid } : undefined),
    } as any,
  };
}

describe("Errors", () => {
  it("creates typed application errors", () => {
    expect(Errors.unauthorized()).toBeInstanceOf(AppError);
    expect(Errors.forbidden().status).toBe(403);
    expect(Errors.notFound().code).toBe("NOT_FOUND");
    expect(Errors.validation("bad", { field: "x" }).details).toEqual({ field: "x" });
    expect(Errors.conflict("dup").status).toBe(409);
    expect(Errors.rateLimited().status).toBe(429);
    expect(Errors.internal().code).toBe("INTERNAL_ERROR");
  });
});

describe("rateLimit", () => {
  it("allows requests under the limit", async () => {
    const { c } = fakeContext("1.2.3.4");
    let called = false;
    await rateLimit({ windowSec: 60, max: 3 })(c, async () => {
      called = true;
    });
    expect(called).toBe(true);
  });

  it("rejects requests over the limit", async () => {
    const { c, kv } = fakeContext("1.2.3.4");
    const guard = rateLimit({ windowSec: 60, max: 2, keyPrefix: "test" });
    await guard(c, async () => {});
    await guard(c, async () => {});
    await expect(guard(c, async () => {})).rejects.toMatchObject({
      code: "RATE_LIMITED",
      status: 429,
    });
    expect([...kv.store.values()]).toContain("2");
  });

  it("keys by authenticated user when available", async () => {
    const { c, kv } = fakeContext("1.2.3.4", "user-42");
    await rateLimit({ windowSec: 60, max: 1, keyPrefix: "u" })(c, async () => {});
    expect([...kv.store.keys()][0]).toContain("user-42");
  });
});

describe("health route", () => {
  it("returns ok with environment metadata", async () => {
    const res = await healthRoutes.request("/", {}, { ENVIRONMENT: "test" } as Env);
    expect(res.status).toBe(200);
    expect(await res.json()).toMatchObject({ status: "ok", env: "test" });
  });
});

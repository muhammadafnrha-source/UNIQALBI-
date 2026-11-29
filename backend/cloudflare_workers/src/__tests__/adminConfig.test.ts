import { beforeEach, describe, expect, it, vi } from "vitest";
import { Hono } from "hono";

vi.mock("../services/firestore", () => ({
  privilegedFetch: vi.fn(),
  writeAudit: vi.fn(async () => undefined),
  completeDeletionJob: vi.fn(async () => undefined),
}));

import { privilegedFetch } from "../services/firestore";
import { adminRoutes } from "../routes/admin";
import type { Env } from "../types";

const env = { ENVIRONMENT: "test", FIREBASE_PROJECT_ID: "uniqalbi-dev" } as Env;
const app = new Hono<{ Bindings: Env }>();
app.use("*", async (c, next) => {
  (c as any).set("user", {
    uid: "admin-1", email: null, role: "platform_admin", universityId: "uni-a",
    permissions: [], rawToken: "token",
  });
  await next();
});
app.onError((err, c) => {
  const e = err as { status?: number; code?: string; message?: string };
  return c.json({ error: { code: e.code ?? "INTERNAL", message: e.message ?? "Error" } }, (e.status ?? 500) as 400);
});
app.route("/admin", adminRoutes as any);

beforeEach(() => {
  vi.clearAllMocks();
});

describe("admin config contract", () => {
  it("exposes an optional config key index", async () => {
    const res = await app.request("/admin/config", {}, env);
    expect(res.status).toBe(200);
    expect(((await res.json()) as any).data).toContain("app");
  });

  it("returns plain values for GET /admin/config/:key", async () => {
    (privilegedFetch as any).mockResolvedValue({
      ok: true,
      json: async () => ({
        name: "projects/uniqalbi-dev/databases/(default)/documents/app_config/global",
        fields: {
          key: { stringValue: "app" },
          values: { mapValue: { fields: { limit: { integerValue: "5" }, enabled: { booleanValue: true } } } },
        },
      }),
    });
    const res = await app.request("/admin/config/app", {}, env);
    expect(res.status).toBe(200);
    expect(((await res.json()) as any).data.values).toMatchObject({ limit: 5, enabled: true });
  });

  it("accepts a values object through POST /admin/config/:key", async () => {
    (privilegedFetch as any)
      .mockResolvedValueOnce({ ok: false, status: 404, json: async () => ({}) })
      .mockResolvedValueOnce({ ok: true, json: async () => ({}) });
    const res = await app.request("/admin/config/app", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ values: { limit: 5, enabled: true }, universityId: "uni-a" }),
    }, env);
    expect(res.status).toBe(200);
    expect(((await res.json()) as any).data).toMatchObject({ key: "app", docId: "uni-a", version: 1 });
    const write = (privilegedFetch as any).mock.calls[1][2];
    const fields = JSON.parse(write.body).fields;
    expect(fields.values.mapValue.fields.limit.integerValue).toBe("5");
    expect(fields.values.mapValue.fields.enabled.booleanValue).toBe(true);
  });

  it("also accepts a plain values body", async () => {
    (privilegedFetch as any)
      .mockResolvedValueOnce({ ok: false, status: 404, json: async () => ({}) })
      .mockResolvedValueOnce({ ok: true, json: async () => ({}) });
    const res = await app.request("/admin/config/features", {
      method: "PUT",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ chat: true }),
    }, env);
    expect(res.status).toBe(200);
    const write = (privilegedFetch as any).mock.calls[1][2];
    expect(JSON.parse(write.body).fields.values.mapValue.fields.chat.booleanValue).toBe(true);
  });
});

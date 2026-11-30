import { beforeEach, describe, expect, it, vi } from "vitest";
import { Hono } from "hono";

vi.mock("../services/firestore", () => ({
  privilegedFetch: vi.fn(),
  writeAudit: vi.fn(async () => undefined),
  completeDeletionJob: vi.fn(async () => undefined),
  createDeletionJob: vi.fn(async () => undefined),
}));
vi.mock("../services/adminAuth", () => ({ setCustomClaims: vi.fn(async () => undefined) }));

import { privilegedFetch } from "../services/firestore";
import { adminRoutes } from "../routes/admin";
import type { Env } from "../types";

const env = { ENVIRONMENT: "test", FIREBASE_PROJECT_ID: "uniqalbi-test" } as Env;
const app = new Hono<{ Bindings: Env }>();
app.use("*", async (c, next) => {
  (c as any).set("user", {
    uid: "admin-1",
    email: "admin@example.com",
    role: c.req.header("X-Role") ?? "university_admin",
    universityId: "uni-a",
    permissions: [],
    rawToken: "token",
  });
  await next();
});
app.onError((err, c) => {
  const e = err as { status?: number; code?: string; message?: string };
  return c.json({ error: { code: e.code ?? "INTERNAL", message: e.message ?? "Error" } }, (e.status ?? 500) as 400);
});
app.route("/admin", adminRoutes as any);

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

let lastQuery: any;

beforeEach(() => {
  vi.clearAllMocks();
  (privilegedFetch as any).mockImplementation(async (_env: Env, path: string, init: RequestInit = {}) => {
    const method = init.method ?? "GET";
    if (path === ":runQuery" && method === "POST") {
      lastQuery = JSON.parse(String(init.body));
      return json([]);
    }
    if (path.startsWith("universities")) return json({ documents: [] });
    if (path.startsWith("food_orders/o1")) {
      if (method === "GET") {
        return json({ name: "projects/x/databases/(default)/documents/food_orders/o1", fields: {
          universityId: { stringValue: "uni-b" },
          status: { stringValue: "pending" },
        } });
      }
      return json({});
    }
    return json({}, 404);
  });
});

describe("admin scope gaps", () => {
  it("forces a university scope even when no universityId query is present", async () => {
    const scoped = await app.request("/admin/universities", { headers: { "X-Role": "customer_support_agent" } }, env);
    expect(scoped.status).toBe(403);

    const platform = await app.request("/admin/universities", { headers: { "X-Role": "super_admin" } }, env);
    expect(platform.status).toBe(200);
  });

  it("forces the university filter on GET /admin/food/orders", async () => {
    const res = await app.request("/admin/food/orders", {}, env);
    expect(res.status).toBe(200);
    expect(JSON.stringify(lastQuery.structuredQuery.where)).toContain("uni-a");

    const cross = await app.request("/admin/food/orders?universityId=uni-b", {}, env);
    expect(cross.status).toBe(403);
  });

  it("asserts the loaded document university on generic food_orders patches", async () => {
    const res = await app.request("/admin/documents/food_orders/o1", {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ status: "confirmed" }),
    }, env);
    expect(res.status).toBe(403);
  });
});

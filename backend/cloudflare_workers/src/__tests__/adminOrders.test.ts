import { beforeEach, describe, expect, it, vi } from "vitest";
import { Hono } from "hono";

vi.mock("../services/firestoreDocs", () => ({
  auditMutation: vi.fn(async () => undefined),
  getDocument: vi.fn(),
  patchDocument: vi.fn(async () => undefined),
  queryDocuments: vi.fn(async () => []),
}));

import { getDocument, patchDocument, queryDocuments } from "../services/firestoreDocs";
import { adminOrdersRoutes } from "../routes/adminOrders";
import type { Env } from "../types";

const env = { ENVIRONMENT: "test", FIREBASE_PROJECT_ID: "uniqalbi-test" } as Env;
const app = new Hono<{ Bindings: Env }>();
app.use("*", async (c, next) => {
  (c as any).set("user", {
    uid: "admin-1",
    email: "admin@example.com",
    role: c.req.header("X-Role") ?? "university_admin",
    universityId: c.req.header("X-University") ?? "uni-a",
    permissions: [],
    rawToken: "token",
  });
  await next();
});
app.onError((err, c) => {
  const e = err as { status?: number; code?: string; message?: string };
  return c.json({ error: { code: e.code ?? "INTERNAL", message: e.message ?? "Error" } }, (e.status ?? 500) as 400);
});
app.route("/orders", adminOrdersRoutes as any);

function orderDoc(universityId: string, overrides: Record<string, any> = {}) {
  return {
    id: "order-1",
    universityId,
    studentId: "student-1",
    vendorId: "vendor-1",
    status: "pending",
    totalMinor: 1250,
    currency: "LKR",
    items: [{ foodItemId: "f1" }, { foodItemId: "f2" }],
    createdAt: "2026-01-01T00:00:00.000Z",
    ...overrides,
  };
}

beforeEach(() => {
  vi.clearAllMocks();
  (queryDocuments as any).mockImplementation(async (_env: Env, _collection: string, filters: any[] = []) => {
    const scope = filters.find((f) => f.field === "universityId")?.value;
    if (scope && scope !== "uni-a") return [];
    return [orderDoc("uni-a")];
  });
  (getDocument as any).mockResolvedValue(orderDoc("uni-a"));
});

describe("unified admin orders API", () => {
  it("forces the caller's university when no universityId query is supplied", async () => {
    const res = await app.request("/orders", {}, env);
    expect(res.status).toBe(200);
    const body = (await res.json()) as any;
    expect(body.meta).toEqual({ universityId: "uni-a" });
    expect(body.data[0]).toMatchObject({
      id: "order-1",
      collection: "food_orders",
      serviceKey: "food",
      universityId: "uni-a",
      status: "pending",
      totalMinor: 1250,
      itemCount: 2,
    });
    const filters = (queryDocuments as any).mock.calls[0][2];
    expect(filters).toContainEqual({ field: "universityId", value: "uni-a" });
  });

  it("rejects a cross-university query for a scoped role", async () => {
    const res = await app.request("/orders?universityId=uni-b", {}, env);
    expect(res.status).toBe(403);
    expect(queryDocuments).not.toHaveBeenCalled();
  });

  it("allows platform admins to request all universities", async () => {
    const res = await app.request("/orders", { headers: { "X-Role": "super_admin" } }, env);
    expect(res.status).toBe(200);
    expect(((await res.json()) as any).meta).toEqual({ universityId: null });
    const filters = (queryDocuments as any).mock.calls[0][2];
    expect(filters.some((f: any) => f.field === "universityId")).toBe(false);
  });

  it("allows orders_admin on the orders queue only", async () => {
    const res = await app.request("/orders", { headers: { "X-Role": "orders_admin" } }, env);
    expect(res.status).toBe(200);
    expect(((await res.json()) as any).meta).toEqual({ universityId: "uni-a" });
  });

  it("excludes archived orders unless explicitly requested", async () => {
    (queryDocuments as any).mockImplementation(async (_env: Env, collection: string) =>
      collection === "food_orders"
        ? [orderDoc("uni-a", { archivedAt: "2026-02-01T00:00:00.000Z" })]
        : [],
    );
    const hidden = await app.request("/orders", {}, env);
    expect(((await hidden.json()) as any).data).toHaveLength(0);
    const included = await app.request("/orders?includeArchived=true", {}, env);
    expect(((await included.json()) as any).data).toHaveLength(1);
  });

  it("validates status transitions and writes only whitelisted fields", async () => {
    const invalid = await app.request("/orders/food_orders/order-1/status", {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ status: "not-a-status" }),
    }, env);
    expect(invalid.status).toBe(400);

    const valid = await app.request("/orders/food_orders/order-1/status", {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ status: "confirmed", totalMinor: 1 }),
    }, env);
    expect(valid.status).toBe(200);
    expect(((await valid.json()) as any).data).toMatchObject({ status: "confirmed", totalMinor: 1250 });
    const patch = (patchDocument as any).mock.calls[0][2];
    expect(patch).toMatchObject({ status: "confirmed", updatedBy: "admin-1" });
    expect(patch.totalMinor).toBeUndefined();
  });

  it("soft-archives an in-scope order", async () => {
    const res = await app.request("/orders/food_orders/order-1/archive", { method: "POST" }, env);
    expect(res.status).toBe(200);
    const data = ((await res.json()) as any).data;
    expect(data.id).toBe("order-1");
    expect(typeof data.archivedAt).toBe("string");
    expect((patchDocument as any).mock.calls[0][2]).toMatchObject({
      archivedBy: "admin-1",
      hiddenForAdmin: true,
    });
  });

  it("rejects status/archive mutations on another university's order", async () => {
    (getDocument as any).mockResolvedValue(orderDoc("uni-b"));
    const status = await app.request("/orders/food_orders/order-1/status", {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ status: "confirmed" }),
    }, env);
    expect(status.status).toBe(403);
    const archive = await app.request("/orders/food_orders/order-1/archive", { method: "POST" }, env);
    expect(archive.status).toBe(403);
    expect(patchDocument).not.toHaveBeenCalled();
  });
});

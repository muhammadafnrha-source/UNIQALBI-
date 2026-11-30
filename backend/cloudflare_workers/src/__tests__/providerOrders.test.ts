import { beforeEach, describe, expect, it, vi } from "vitest";
import { Hono } from "hono";

const firestore = vi.hoisted(() => ({
  auditMutation: vi.fn(async () => undefined),
  getDocument: vi.fn(),
  patchDocument: vi.fn(async () => undefined),
  queryDocuments: vi.fn(async () => []),
}));
vi.mock("../services/firestoreDocs", () => firestore);

// isVendorOwner() falls back to a privileged vendors/{id} read when an order
// carries an explicit foreign vendor id. Keep that lookup offline in this suite.
vi.mock("../services/firestore", () => ({
  privilegedFetch: vi.fn(async () => new Response(JSON.stringify({}), { status: 404 })),
}));

vi.mock("../middleware/auth", async (importOriginal) => {
  const actual = await importOriginal<typeof import("../middleware/auth")>();
  return {
    ...actual,
    requireActiveProvider: async (c: any, next: any) => {
      c.set("providerProfile", {
        uid: "p1",
        email: "provider@example.com",
        displayName: "Provider",
        universityId: "uni-a",
        serviceCategoryKeys: ["food"],
        serviceCategoryIds: ["food"],
        status: "active",
        approved: true,
      });
      await next();
    },
  };
});

import { providerOrderRoutes } from "../routes/providerOrders";
import type { Env } from "../types";

const env = { ENVIRONMENT: "test", FIREBASE_PROJECT_ID: "uniqalbi-test" } as Env;
const app = new Hono<{ Bindings: Env }>();
app.use("*", async (c, next) => {
  (c as any).set("user", {
    uid: "p1",
    email: "provider@example.com",
    role: "provider",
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
app.route("/provider", providerOrderRoutes as any);

function orderDoc(overrides: Record<string, any> = {}) {
  return {
    id: "order-1",
    universityId: "uni-a",
    studentId: "student-1",
    providerId: "p1",
    vendorId: "p1",
    status: "pending",
    totalMinor: 500,
    currency: "LKR",
    createdAt: "2026-01-01T00:00:00.000Z",
    ...overrides,
  };
}

beforeEach(() => {
  vi.clearAllMocks();
  (firestore.queryDocuments as any).mockImplementation(async (_env: Env, collection: string) =>
    collection === "food_orders" ? [orderDoc()] : [],
  );
  (firestore.getDocument as any).mockResolvedValue(orderDoc());
});

describe("provider orders API", () => {
  it("lists only orders owned by the provider and scoped to their university", async () => {
    (firestore.queryDocuments as any).mockImplementation(async (_env: Env, collection: string) =>
      collection === "food_orders"
        ? [
            orderDoc(),
            orderDoc({ id: "other", providerId: "p2", vendorId: "p2" }),
            orderDoc({ id: "archived", archivedAt: "2026-02-01T00:00:00.000Z" }),
          ]
        : [],
    );
    const res = await app.request("/provider/orders", {}, env);
    expect(res.status).toBe(200);
    const body = (await res.json()) as any;
    expect(body.meta).toEqual({ universityId: "uni-a" });
    expect(body.data.map((item: any) => item.id)).toEqual(["order-1"]);
    expect(body.data[0]).toMatchObject({ serviceKey: "food", collection: "food_orders" });
    const filters = (firestore.queryDocuments as any).mock.calls[0][2];
    expect(filters).toContainEqual({ field: "universityId", value: "uni-a" });
  });

  it("updates status on an owned order using whitelisted fields", async () => {
    const res = await app.request("/provider/orders/food_orders/order-1/status", {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ status: "confirmed" }),
    }, env);
    expect(res.status).toBe(200);
    expect(((await res.json()) as any).data.status).toBe("confirmed");
    expect((firestore.patchDocument as any).mock.calls[0][2]).toMatchObject({
      status: "confirmed", updatedBy: "p1",
    });
  });

  it("rejects mutations on orders owned by another provider", async () => {
    (firestore.getDocument as any).mockResolvedValue(orderDoc({ providerId: "p2", vendorId: "p2" }));
    const res = await app.request("/provider/orders/food_orders/order-1/status", {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ status: "confirmed" }),
    }, env);
    expect(res.status).toBe(403);
    expect(firestore.patchDocument).not.toHaveBeenCalled();
  });

  it("rejects cross-university orders even when the provider id matches", async () => {
    (firestore.getDocument as any).mockResolvedValue(orderDoc({ universityId: "uni-b" }));
    const res = await app.request("/provider/orders/food_orders/order-1/archive", {
      method: "POST",
    }, env);
    expect(res.status).toBe(403);
  });

  it("soft-archives an owned order with hiddenForProvider", async () => {
    const res = await app.request("/provider/orders/food_orders/order-1/archive", {
      method: "POST",
    }, env);
    expect(res.status).toBe(200);
    expect((firestore.patchDocument as any).mock.calls[0][2]).toMatchObject({
      archivedBy: "p1",
      hiddenForProvider: true,
    });
  });
});

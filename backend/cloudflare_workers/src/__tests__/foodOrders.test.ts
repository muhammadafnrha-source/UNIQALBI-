import { beforeEach, describe, expect, it, vi } from "vitest";
import { Hono } from "hono";

vi.mock("../services/firestore", () => ({
  privilegedFetch: vi.fn(),
  writeAudit: vi.fn(async () => undefined),
}));

import { privilegedFetch } from "../services/firestore";
import { foodRoutes } from "../routes/food";
import type { Env } from "../types";

const env = { ENVIRONMENT: "test", FIREBASE_PROJECT_ID: "uniqalbi-test" } as Env;
const app = new Hono<{ Bindings: Env }>();
app.use("*", async (c, next) => {
  (c as any).set("user", {
    uid: "student-1",
    email: "student@example.com",
    role: c.req.header("X-Role") ?? "student",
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
app.route("/food", foodRoutes as any);

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

const fetchMock = vi.fn();
vi.stubGlobal("fetch", fetchMock);

const validOrder = {
  vendorId: "vendor-1",
  universityId: "uni-a",
  items: [{
    foodItemId: "f1",
    quantity: 2,
    variationId: "large",
    addonIds: ["extra-egg"],
    specialInstructions: "no onion",
  }],
  paymentMethod: "cash_on_collection",
};

beforeEach(() => {
  vi.clearAllMocks();
  (privilegedFetch as any).mockImplementation(async (_env: Env, path: string) => {
    if (path === "food_items/f1") {
      return json({
        fields: {
          status: { stringValue: "active" },
          name: { stringValue: "Kottu" },
          categoryId: { stringValue: "lunch" },
          originalPriceMinor: { integerValue: "1000" },
          offerPriceMinor: { integerValue: "800" },
        },
      });
    }
    return json({ error: "not found" }, 404);
  });
  fetchMock.mockImplementation(async () => json({}, 201));
});

describe("food order pricing", () => {
  it("persists per-item pricing, variations, addons and a real pricing snapshot", async () => {
    const res = await app.request("/food/orders", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(validOrder),
    }, env);
    expect(res.status).toBe(201);
    expect(((await res.json()) as any).data).toMatchObject({ totalMinor: 1600 });

    const call = fetchMock.mock.calls.find((args: any[]) => String(args[0]).includes("food_orders")) as any[] | undefined;
    expect(call).toBeDefined();
    const fields = JSON.parse(String(call![1].body)).fields;
    const item = fields.items.arrayValue.values[0].mapValue.fields;
    expect(item).toMatchObject({
      variationId: { stringValue: "large" },
      specialInstructions: { stringValue: "no onion" },
      originalPriceMinor: { integerValue: "1000" },
      offerPriceMinor: { integerValue: "800" },
      unitPriceMinor: { integerValue: "800" },
      lineTotalMinor: { integerValue: "1600" },
    });
    expect(item.addonIds.arrayValue.values).toEqual([{ stringValue: "extra-egg" }]);
    expect(fields.serviceKey).toEqual({ stringValue: "food" });
    expect(fields.subtotalMinor).toEqual({ integerValue: "1600" });
    expect(fields.totalMinor).toEqual({ integerValue: "1600" });
    const snapshot = JSON.parse(fields.pricingSnapshot.stringValue);
    expect(snapshot).toMatchObject({
      totalMinor: 1600,
      items: [{ unitPriceMinor: 800, originalPriceMinor: 1000, offerPriceMinor: 800 }],
    });
  });

  it("limits order creation to students and providers", async () => {
    const res = await app.request("/food/orders", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Role": "university_admin" },
      body: JSON.stringify(validOrder),
    }, env);
    expect(res.status).toBe(403);
    expect(fetchMock).not.toHaveBeenCalled();
  });
});

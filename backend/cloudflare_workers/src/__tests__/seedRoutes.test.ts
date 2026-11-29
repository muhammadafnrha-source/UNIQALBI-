import { beforeEach, describe, expect, it, vi } from "vitest";
import { Hono } from "hono";

vi.mock("../services/firestoreDocs", () => ({
  getDocument: vi.fn(),
  createDocument: vi.fn(),
  patchDocument: vi.fn(),
  auditMutation: vi.fn(async () => undefined),
}));

import { getDocument, createDocument } from "../services/firestoreDocs";
import { adminSeedRoutes } from "../routes/adminSeed";
import { FOOD_CATEGORIES, SERVICE_CATEGORIES } from "../services/catalog";
import type { Env } from "../types";

const env = { ENVIRONMENT: "test", FIREBASE_PROJECT_ID: "uniqalbi-dev" } as Env;
const app = new Hono<{ Bindings: Env }>();
app.use("*", async (c, next) => {
  (c as any).set("user", {
    uid: "admin-1", email: null, role: "platform_admin", universityId: null,
    permissions: [], rawToken: "token",
  });
  await next();
});
app.route("/seed", adminSeedRoutes as any);

beforeEach(() => {
  vi.clearAllMocks();
  (getDocument as any).mockResolvedValue(null);
});

describe("catalogue seed endpoints", () => {
  it("creates all food categories once and is idempotent", async () => {
    const first = await app.request("/seed/food-categories", { method: "POST" }, env);
    expect(first.status).toBe(200);
    expect(await first.json()).toMatchObject({ data: { created: FOOD_CATEGORIES.length, total: FOOD_CATEGORIES.length } });
    expect((createDocument as any)).toHaveBeenCalledTimes(FOOD_CATEGORIES.length);

    vi.clearAllMocks();
    (getDocument as any).mockImplementation(async (_env: unknown, path: string) => ({ id: String(path).split("/").pop() }));
    const second = await app.request("/seed/food-categories", { method: "POST" }, env);
    expect(await second.json()).toMatchObject({ data: { created: 0, updated: 0 } });
    expect((createDocument as any)).not.toHaveBeenCalled();
  });

  it("seeds supported service categories with the contract ids", async () => {
    const res = await app.request("/seed/service-categories", { method: "POST" }, env);
    expect(res.status).toBe(200);
    expect((createDocument as any)).toHaveBeenCalledTimes(SERVICE_CATEGORIES.length);
    const ids = (createDocument as any).mock.calls.map((call: any[]) => call[2]);
    expect(ids).toContain("food");
    expect(ids).toContain("uniqsnap");
    expect(ids).toContain("drone_delivery");
  });
});

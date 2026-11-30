import { beforeEach, describe, expect, it, vi } from "vitest";
import { Hono } from "hono";

const state = vi.hoisted(() => ({
  profile: {
    uid: "p1",
    email: "provider@example.com",
    displayName: "Provider",
    universityId: "uni-a",
    serviceCategoryKeys: ["food"],
    serviceCategoryIds: ["food"],
    status: "active",
    approved: true,
  } as {
    uid: string;
    email: string | null;
    displayName: string;
    universityId: string | null;
    serviceCategoryKeys: string[];
    serviceCategoryIds: string[];
    status: string;
    approved: boolean;
  },
  user: {
    uid: "p1",
    email: "provider@example.com",
    role: "provider",
    universityId: "uni-a" as string | null,
    permissions: [] as string[],
    rawToken: "token",
  },
}));

vi.mock("../services/firestoreDocs", () => ({
  createDocument: vi.fn(async () => undefined),
  getDocument: vi.fn(),
  listDocuments: vi.fn(async () => []),
  patchDocument: vi.fn(async () => undefined),
  auditMutation: vi.fn(async () => undefined),
}));

vi.mock("../middleware/auth", async (importOriginal) => {
  const actual = await importOriginal<typeof import("../middleware/auth")>();
  return {
    ...actual,
    requireActiveProvider: async (c: any, next: any) => {
      c.set("providerProfile", { ...state.profile });
      await next();
    },
  };
});

import { createDocument, getDocument, listDocuments, patchDocument } from "../services/firestoreDocs";
import { providerRoutes } from "../routes/providerListings";
import type { Env } from "../types";

const env = { ENVIRONMENT: "test", FIREBASE_PROJECT_ID: "uniqalbi-dev" } as Env;
const app = new Hono<{ Bindings: Env }>();
app.use("*", async (c, next) => {
  (c as any).set("user", { ...state.user, permissions: [...state.user.permissions] });
  await next();
});
app.onError((err, c) => {
  const e = err as { status?: number; code?: string; message?: string };
  return c.json({ error: { code: e.code ?? "INTERNAL", message: e.message ?? "Error" } }, (e.status ?? 500) as 400);
});
app.route("/provider", providerRoutes as any);

const existing = {
  id: "l1",
  providerId: "p1",
  vendorId: "p1",
  universityId: "uni-a",
  serviceKey: "food",
  categoryId: "breakfast",
  title: "Old title",
  description: "Old description",
  imageUrl: "",
  originalPriceMinor: 1200,
  offerPriceMinor: null,
  priceMinor: 1200,
  currency: "LKR",
  available: true,
  approvalStatus: "approved",
  status: "active",
};

const validCreateBody = {
  serviceKey: "food",
  categoryId: "breakfast",
  title: "Kottu",
  description: "",
  imageUrl: "",
  originalPriceMinor: 850,
  currency: "LKR",
  available: true,
};

const activeProfile = () => ({
  uid: "p1",
  email: "provider@example.com",
  displayName: "Provider",
  universityId: "uni-a" as string | null,
  serviceCategoryKeys: ["food"],
  serviceCategoryIds: ["food"],
  status: "active",
  approved: true,
});

beforeEach(() => {
  vi.clearAllMocks();
  state.profile = activeProfile();
  state.user.universityId = "uni-a";
  (getDocument as any).mockResolvedValue({ ...existing });
  (listDocuments as any).mockResolvedValue([]);
});

async function post(body: Record<string, unknown>) {
  return app.request(
    "/provider/listings",
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
    },
    env,
  );
}

describe("provider dashboard API shapes", () => {
  it("updates a listing when id is supplied in the JSON body", async () => {
    const res = await app.request(
      "/provider/listings",
      {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ ...existing, title: "New title" }),
      },
      env,
    );
    expect(res.status).toBe(200);
    const body = (await res.json()) as any;
    expect(body.data).toMatchObject({
      id: "l1", title: "New title", approvalStatus: "approved", status: "active",
    });
    expect((patchDocument as any).mock.calls[0][1]).toBe("service_listings/l1");
  });

  it("keeps an unavailable listing hidden when a content patch omits available", async () => {
    (getDocument as any).mockResolvedValue({ ...existing, available: false });
    const res = await app.request(
      "/provider/listings/l1",
      {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ title: "Renamed but hidden" }),
      },
      env,
    );
    expect(res.status).toBe(200);
    const body = (await res.json()) as any;
    expect(body.data).toMatchObject({
      title: "Renamed but hidden",
      available: false,
      approvalStatus: "approved",
      status: "active",
    });
    expect((patchDocument as any).mock.calls[0][2]).not.toHaveProperty("available");
  });

  it("publishes an explicit availability change immediately", async () => {
    (getDocument as any).mockResolvedValue({ ...existing, available: false });
    const res = await app.request(
      "/provider/listings/l1",
      {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ available: true }),
      },
      env,
    );
    expect(res.status).toBe(200);
    expect(((await res.json()) as any).data).toMatchObject({
      available: true,
      approvalStatus: "approved",
      status: "active",
    });
    expect((patchDocument as any).mock.calls[0][2]).toMatchObject({ available: true });
  });

  it("deletes a listing via ?id=", async () => {
    const res = await app.request("/provider/listings?id=l1", { method: "DELETE" }, env);
    expect(res.status).toBe(200);
    expect(((await res.json()) as any).data).toMatchObject({
      id: "l1", approvalStatus: "removed", status: "removed", available: false,
    });
    expect((patchDocument as any).mock.calls[0][2]).toMatchObject({ available: false });
  });

  it("creates a listing without client universityId and derives pricing", async () => {
    const res = await post({
      ...validCreateBody,
      offerPriceMinor: 700,
      ingredients: ["rice", "egg"],
      allergens: ["egg"],
      variations: [{ id: "v1", name: "Extra egg", priceMinor: 100 }],
      addons: [{ id: "a1", name: "Gravy", priceMinor: 50 }],
      stock: 20,
      prepTimeMinutes: 15,
      mealSchedule: ["lunch"],
    });
    expect(res.status).toBe(201);
    const body = (await res.json()) as any;
    expect(body.data).toMatchObject({
      title: "Kottu",
      imageUrl: "",
      providerId: "p1",
      universityId: "uni-a",
      originalPriceMinor: 850,
      offerPriceMinor: 700,
      priceMinor: 700,
      approvalStatus: "approved",
      status: "active",
      categoryId: "breakfast",
      ingredients: ["rice", "egg"],
      stock: 20,
      prepTimeMinutes: 15,
      mealSchedule: ["lunch"],
    });
    const saved = (createDocument as any).mock.calls[0][3];
    expect(saved).toMatchObject({
      universityId: "uni-a",
      categoryId: "breakfast",
      priceMinor: 700,
      ingredients: ["rice", "egg"],
    });
    expect(saved.universityId).toBe("uni-a");
    expect((createDocument as any).mock.calls[0][2]).toBeTruthy();
  });

  it("accepts assignment through real serviceCategoryIds with no serviceCategoryKeys", async () => {
    state.profile.serviceCategoryKeys = [];
    state.profile.serviceCategoryIds = ["cat-food"];
    (listDocuments as any).mockImplementation(async (_env: Env, path: string) =>
      path.startsWith("service_categories")
        ? [{ id: "cat-food", key: "food", name: "Food", status: "active" }]
        : [],
    );
    const res = await post(validCreateBody);
    expect(res.status).toBe(201);
    expect(((await res.json()) as any).data).toMatchObject({ serviceKey: "food", universityId: "uni-a" });
  });

  it("derives the university from the provider profile when claims omit it", async () => {
    state.user.universityId = null;
    const res = await post(validCreateBody);
    expect(res.status).toBe(201);
    expect(((await res.json()) as any).data.universityId).toBe("uni-a");
  });

  it("surfaces a clear error for an unassigned service category", async () => {
    state.profile.serviceCategoryKeys = ["jobs"];
    state.profile.serviceCategoryIds = [];
    const res = await post(validCreateBody);
    expect(res.status).toBe(403);
    expect(((await res.json()) as any).error.message).toContain("not assigned to food");
    expect(createDocument).not.toHaveBeenCalled();
  });

  it("requires a real, non-empty categoryId", async () => {
    const res = await post({ ...validCreateBody, categoryId: "" });
    expect(res.status).toBe(400);
    expect(((await res.json()) as any).error.message).toContain("categoryId is required");
    expect(createDocument).not.toHaveBeenCalled();
  });

  it("accepts a live custom food category document id", async () => {
    (listDocuments as any).mockImplementation(async (_env: Env, path: string) =>
      path.startsWith("food_categories")
        ? [{ id: "meal-77", key: "special", name: "Special", status: "active" }]
        : [],
    );
    const res = await post({ ...validCreateBody, categoryId: "meal-77" });
    expect(res.status).toBe(201);
    expect(((await res.json()) as any).data.categoryId).toBe("meal-77");
  });

  it("rejects invalid original/offer pricing with a readable message", async () => {
    const invalidBodies = [
      { ...validCreateBody, originalPriceMinor: 0 },
      { ...validCreateBody, originalPriceMinor: 100_000_001 },
      { ...validCreateBody, offerPriceMinor: 0 },
      { ...validCreateBody, offerPriceMinor: 900 },
    ];
    for (const body of invalidBodies) {
      const res = await post(body);
      expect(res.status).toBe(400);
      expect(((await res.json()) as any).error.message).toBeTruthy();
    }
    expect(createDocument).not.toHaveBeenCalled();
  });

  it("recomputes priceMinor on PATCH and ignores a conflicting client priceMinor", async () => {
    const res = await app.request(
      "/provider/listings/l1",
      {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ offerPriceMinor: 900, priceMinor: 1, title: "New title" }),
      },
      env,
    );
    expect(res.status).toBe(200);
    const body = (await res.json()) as any;
    expect(body.data).toMatchObject({
      originalPriceMinor: 1200, offerPriceMinor: 900, priceMinor: 900,
    });
    expect((patchDocument as any).mock.calls[0][2]).toMatchObject({
      originalPriceMinor: 1200, offerPriceMinor: 900, priceMinor: 900,
    });
  });

  it("returns flat listings with pricing and detail fields", async () => {
    (listDocuments as any).mockResolvedValue([{ ...existing, offerPriceMinor: 999, priceMinor: 999 }]);
    const res = await app.request("/provider/listings", {}, env);
    expect(res.status).toBe(200);
    const data = ((await res.json()) as any).data;
    expect(data[0]).toMatchObject({
      id: "l1",
      title: "Old title",
      approvalStatus: "approved",
      offerPriceMinor: 999,
      priceMinor: 999,
    });
    expect(data[0].fields).toBeUndefined();
  });
});

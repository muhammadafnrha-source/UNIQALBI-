import { beforeEach, describe, expect, it, vi } from "vitest";
import { Hono } from "hono";

vi.mock("../services/firestoreDocs", () => ({
  createDocument: vi.fn(async () => undefined),
  getDocument: vi.fn(),
  listDocuments: vi.fn(async () => []),
  patchDocument: vi.fn(async () => undefined),
  auditMutation: vi.fn(async () => undefined),
}));

vi.mock("../middleware/auth", () => ({
  assertProviderCategory: vi.fn(),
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
}));

import { createDocument, getDocument, listDocuments, patchDocument } from "../services/firestoreDocs";
import { providerRoutes } from "../routes/providerListings";
import type { Env } from "../types";

const env = { ENVIRONMENT: "test", FIREBASE_PROJECT_ID: "uniqalbi-dev" } as Env;
const app = new Hono<{ Bindings: Env }>();
app.use("*", async (c, next) => {
  (c as any).set("user", {
    uid: "p1", email: "provider@example.com", role: "provider", universityId: "uni-a",
    permissions: [], rawToken: "token",
  });
  await next();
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
  priceMinor: 1200,
  currency: "LKR",
  available: true,
  approvalStatus: "approved",
  status: "active",
};

beforeEach(() => {
  vi.clearAllMocks();
  (getDocument as any).mockResolvedValue({ ...existing });
});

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
      id: "l1", title: "New title", approvalStatus: "pending", status: "pending",
    });
    expect((patchDocument as any).mock.calls[0][1]).toBe("service_listings/l1");
  });

  it("deletes a listing via ?id=", async () => {
    const res = await app.request("/provider/listings?id=l1", { method: "DELETE" }, env);
    expect(res.status).toBe(200);
    expect(((await res.json()) as any).data).toMatchObject({
      id: "l1", approvalStatus: "removed", status: "removed", available: false,
    });
    expect((patchDocument as any).mock.calls[0][2]).toMatchObject({ available: false });
  });

  it("creates a listing and returns the full flat listing shape", async () => {
    (createDocument as any).mockResolvedValue(undefined);
    const res = await app.request(
      "/provider/listings",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          serviceKey: "food", universityId: "uni-a", categoryId: "breakfast",
          title: "Kottu", description: "", imageUrl: "", priceMinor: 850,
          currency: "LKR", available: true,
        }),
      },
      env,
    );
    expect(res.status).toBe(201);
    expect(((await res.json()) as any).data).toMatchObject({
      title: "Kottu", imageUrl: "", providerId: "p1", universityId: "uni-a",
      approvalStatus: "pending", status: "pending",
    });
  });

  it("returns flat listings for GET /provider/listings", async () => {
    (listDocuments as any).mockResolvedValue([{ ...existing }]);
    const res = await app.request("/provider/listings", {}, env);
    expect(res.status).toBe(200);
    const data = ((await res.json()) as any).data;
    expect(data[0]).toMatchObject({ id: "l1", title: "Old title", approvalStatus: "approved" });
    expect(data[0].fields).toBeUndefined();
  });
});

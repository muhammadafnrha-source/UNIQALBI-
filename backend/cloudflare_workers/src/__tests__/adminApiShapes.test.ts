import { beforeEach, describe, expect, it, vi } from "vitest";
import { Hono } from "hono";

vi.mock("../services/firestoreDocs", () => ({
  createDocument: vi.fn(async () => undefined),
  getDocument: vi.fn(),
  listDocuments: vi.fn(async () => []),
  patchDocument: vi.fn(async () => undefined),
  auditMutation: vi.fn(async () => undefined),
}));

vi.mock("../services/adminAuth", () => ({
  createAuthUser: vi.fn(async () => ({ uid: "new-provider" })),
  disableAuthUser: vi.fn(async () => undefined),
  resetAuthPassword: vi.fn(async () => undefined),
  setCustomClaims: vi.fn(async () => undefined),
  lookupAuthUser: vi.fn(async () => null),
}));

import {
  createDocument,
  getDocument,
  listDocuments,
  patchDocument,
} from "../services/firestoreDocs";
import { resetAuthPassword, setCustomClaims } from "../services/adminAuth";
import { adminBannerRoutes } from "../routes/adminContent";
import { adminListingRoutes } from "../routes/adminListings";
import { adminModerationRoutes, adminUniqSnapActionRoutes } from "../routes/adminModeration";
import { adminProviderRoutes } from "../routes/adminProviders";
import { adminRoleRoutes } from "../routes/adminRoles";
import type { Env } from "../types";

const env = { ENVIRONMENT: "test", FIREBASE_PROJECT_ID: "uniqalbi-dev" } as Env;
const app = new Hono<{ Bindings: Env }>();
app.use("*", async (c, next) => {
  (c as any).set("user", {
    uid: "admin-1",
    email: "admin@example.com",
    role: c.req.header("X-Role") ?? "platform_admin",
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
app.route("/banners", adminBannerRoutes as any);
app.route("/listings", adminListingRoutes as any);
app.route("/moderation", adminModerationRoutes as any);
app.route("/providers", adminProviderRoutes as any);
app.route("/roles", adminRoleRoutes as any);
app.route("/uniqsnap", adminUniqSnapActionRoutes as any);

beforeEach(() => {
  vi.clearAllMocks();
  (listDocuments as any).mockResolvedValue([]);
  (getDocument as any).mockResolvedValue(null);
});

describe("Admin Dashboard Worker contract", () => {
  it("accepts a plain banner payload", async () => {
    const res = await app.request("/banners", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        title: "Welcome",
        imageUrl: "https://cdn.example.test/banners/u1/x.png",
        universityIds: ["uni-a"],
      }),
    }, env);
    expect(res.status).toBe(201);
    const body = (await res.json()) as any;
    expect(typeof body.data.id).toBe("string");
    expect((createDocument as any).mock.calls[0][2]).toBe(body.data.id);
  });

  it("returns a flat user list from GET /admin/roles", async () => {
    (listDocuments as any).mockImplementation(async (_env: unknown, path: string) =>
      path.startsWith("users")
        ? [{ id: "u1", uid: "u1", email: "u@example.com", role: "student", permissions: [] }]
        : [],
    );
    const res = await app.request("/roles", {}, env);
    expect(res.status).toBe(200);
    const data = ((await res.json()) as any).data;
    expect(Array.isArray(data)).toBe(true);
    expect(data[0]).toMatchObject({ uid: "u1", role: "student" });
  });

  it("assigns role and permissions from one PATCH /admin/roles body", async () => {
    (getDocument as any).mockResolvedValue({
      id: "u1", uid: "u1", universityId: "uni-a", role: "student", permissions: [],
    });
    const res = await app.request("/roles", {
      method: "PATCH",
      headers: { "Content-Type": "application/json", "X-Role": "super_admin" },
      body: JSON.stringify({
        userId: "u1",
        role: "content_moderator",
        permissions: { moderation: true, billing: false },
      }),
    }, env);
    expect(res.status).toBe(200);
    expect((patchDocument as any).mock.calls[0][2]).toMatchObject({
      role: "content_moderator",
      permissions: ["moderation"],
    });
    expect((setCustomClaims as any).mock.calls[0][2]).toMatchObject({
      role: "content_moderator",
      permissions: ["moderation"],
    });
  });

  it("lists moderation items with queue/status/university filters", async () => {
    (listDocuments as any).mockImplementation(async (_env: unknown, path: string) =>
      path.startsWith("community_reports")
        ? [{ id: "r1", universityId: "uni-a", status: "pending", targetId: "p1", targetType: "post", reason: "spam" }]
        : [],
    );
    const res = await app.request("/moderation/reports?status=pending&universityId=uni-a", {}, env);
    expect(res.status).toBe(200);
    const body = (await res.json()) as any;
    expect(body.queue).toBe("reports");
    expect(body.data[0]).toMatchObject({ id: "r1", targetId: "p1", status: "pending" });
  });

  it("resolves a moderation item with an action", async () => {
    (getDocument as any).mockResolvedValue({
      id: "s1", universityId: "uni-a", status: "active", snapId: "s1",
    });
    const res = await app.request("/moderation/uniqsnap/s1", {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ action: "hide", notes: "policy", assignedTo: "admin-1" }),
    }, env);
    expect(res.status).toBe(200);
    expect(((await res.json()) as any).data).toMatchObject({ id: "s1", status: "hidden" });
    expect((patchDocument as any).mock.calls[0][2]).toMatchObject({ status: "hidden", notes: "policy" });
  });

  it("supports UniqSnap hide/restrict/remove action endpoints", async () => {
    (getDocument as any).mockResolvedValue({ id: "s1", universityId: "uni-a", status: "active" });
    const res = await app.request("/uniqsnap/s1/restrict", { method: "POST" }, env);
    expect(res.status).toBe(200);
    expect(((await res.json()) as any).data).toMatchObject({ id: "s1", action: "restrict", status: "restricted" });
    expect((patchDocument as any).mock.calls[0][2]).toMatchObject({ moderationStatus: "restricted" });
  });

  it("creates a listing through a plain POST /admin/listings body", async () => {
    const res = await app.request("/listings", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        universityId: "uni-a",
        serviceKey: "food",
        title: "Kottu",
        priceMinor: 850,
        currency: "LKR",
      }),
    }, env);
    expect(res.status).toBe(201);
    expect(((await res.json()) as any).data).toMatchObject({
      approvalStatus: "pending", status: "pending", available: true,
    });
    expect((createDocument as any).mock.calls[0][1]).toBe("service_listings");
  });

  it("updates a listing when approvalStatus is sent in a plain PATCH body", async () => {
    (getDocument as any).mockResolvedValue({
      id: "l1", universityId: "uni-a", approvalStatus: "pending", status: "pending",
    });
    const res = await app.request("/listings", {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ id: "l1", approvalStatus: "approved" }),
    }, env);
    expect(res.status).toBe(200);
    expect((patchDocument as any).mock.calls[0][2]).toMatchObject({
      approvalStatus: "approved", status: "active", available: true,
    });
  });

  it("removes a listing by path id", async () => {
    (getDocument as any).mockResolvedValue({ id: "l1", universityId: "uni-a" });
    const res = await app.request("/listings/l1", { method: "DELETE" }, env);
    expect(res.status).toBe(200);
    expect((patchDocument as any).mock.calls[0][2]).toMatchObject({
      approvalStatus: "removed", status: "removed", available: false,
    });
  });

  it("mints a one-time provider password when the client sends no body", async () => {
    (getDocument as any).mockResolvedValue({ id: "p1", universityId: "uni-a" });
    const res = await app.request("/providers/p1/reset-password", { method: "POST" }, env);
    expect(res.status).toBe(200);
    const data = ((await res.json()) as any).data;
    expect(data.passwordReset).toBe(true);
    expect(data.temporaryPassword.length).toBeGreaterThanOrEqual(8);
    expect((resetAuthPassword as any).mock.calls[0][2]).toBe(data.temporaryPassword);
  });
});

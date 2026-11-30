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
  auditMutation,
  createDocument,
  getDocument,
  listDocuments,
  patchDocument,
} from "../services/firestoreDocs";
import { disableAuthUser, resetAuthPassword, setCustomClaims } from "../services/adminAuth";
import { adminBannerRoutes } from "../routes/adminContent";
import { adminListingRoutes } from "../routes/adminListings";
import { adminModerationRoutes, adminUniqSnapActionRoutes } from "../routes/adminModeration";
import { adminProviderRoutes } from "../routes/adminProviders";
import { adminOrdersAdminRoutes } from "../routes/adminOrdersAdmins";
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
app.route("/orders-admins", adminOrdersAdminRoutes as any);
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

  it("approves an account deletion request by disabling the user", async () => {
    (getDocument as any).mockResolvedValue({
      id: "dr1",
      universityId: "uni-a",
      status: "pending",
      targetId: "student-1",
      userId: "student-1",
      targetType: "account",
    });
    const res = await app.request("/moderation/deletions/dr1", {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ action: "approve", notes: "verified" }),
    }, env);
    expect(res.status).toBe(200);
    expect(((await res.json()) as any).data).toMatchObject({ id: "dr1", status: "actioned" });
    expect((disableAuthUser as any).mock.calls[0]).toEqual([env, "student-1"]);
    const userPatch = (patchDocument as any).mock.calls.find((call: any[]) => call[1] === "users/student-1");
    expect(userPatch?.[2]).toMatchObject({ status: "deleted", deletionRequestId: "dr1" });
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

  it("creates a provider and returns the one-time temporary password without persisting it", async () => {
    (listDocuments as any).mockImplementation(async (_env: unknown, path: string) =>
      path.startsWith("universities") ? [{ id: "uni-a", status: "active" }] : [],
    );
    const temporaryPassword = "TempPass123!";
    const res = await app.request(
      "/providers",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: "provider@example.com",
          temporaryPassword,
          displayName: "Provider One",
          universityId: "uni-a",
          serviceCategoryKeys: ["food"],
        }),
      },
      env,
    );
    expect(res.status).toBe(201);
    const data = ((await res.json()) as any).data;
    expect(data).toMatchObject({
      uid: "new-provider",
      status: "pending",
      approved: false,
      temporaryPassword,
    });

    const serializedWrites = JSON.stringify([
      ...(createDocument as any).mock.calls,
      ...(patchDocument as any).mock.calls,
      ...(auditMutation as any).mock.calls,
    ]);
    expect(serializedWrites).not.toContain(temporaryPassword);
  });

  it("creates an orders admin with scoped claims and returns the password once", async () => {
    (listDocuments as any).mockImplementation(async (_env: unknown, path: string) =>
      path.startsWith("universities") ? [{ id: "uni-a", status: "active" }] : [],
    );
    const temporaryPassword = "OrdersPass123!";
    const res = await app.request("/orders-admins", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Role": "super_admin" },
      body: JSON.stringify({
        email: "orders@example.com",
        displayName: "Orders Admin",
        universityId: "uni-a",
        temporaryPassword,
      }),
    }, env);
    expect(res.status).toBe(201);
    const data = ((await res.json()) as any).data;
    expect(data).toMatchObject({
      uid: "new-provider",
      role: "orders_admin",
      universityId: "uni-a",
      status: "active",
      temporaryPassword,
    });
    expect((setCustomClaims as any).mock.calls[0][2]).toEqual({
      role: "orders_admin",
      universityId: "uni-a",
      permissions: [],
      status: "active",
    });
    expect((createDocument as any).mock.calls[0][3]).toMatchObject({
      role: "orders_admin",
      universityId: "uni-a",
      permissions: [],
      status: "active",
    });
    const serializedWrites = JSON.stringify([
      ...(createDocument as any).mock.calls,
      ...(patchDocument as any).mock.calls,
      ...(auditMutation as any).mock.calls,
    ]);
    expect(serializedWrites).not.toContain(temporaryPassword);
  });

  it("mints a temporary password when orders admin creation omits one", async () => {
    (listDocuments as any).mockImplementation(async (_env: unknown, path: string) =>
      path.startsWith("universities") ? [{ id: "uni-a", status: "active" }] : [],
    );
    const res = await app.request("/orders-admins", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Role": "super_admin" },
      body: JSON.stringify({
        email: "orders2@example.com",
        displayName: "Orders Admin Two",
        universityId: "uni-a",
      }),
    }, env);
    expect(res.status).toBe(201);
    expect(((await res.json()) as any).data.temporaryPassword.length).toBeGreaterThanOrEqual(8);
  });

  it("supports orders admin status changes and password resets", async () => {
    (getDocument as any).mockResolvedValue({
      id: "oa1", uid: "oa1", role: "orders_admin", universityId: "uni-a", status: "active", permissions: [],
    });
    const patched = await app.request("/orders-admins/oa1", {
      method: "PATCH",
      headers: { "Content-Type": "application/json", "X-Role": "super_admin" },
      body: JSON.stringify({ status: "disabled" }),
    }, env);
    expect(patched.status).toBe(200);
    expect((disableAuthUser as any).mock.calls[0]).toEqual([env, "oa1"]);
    expect((setCustomClaims as any).mock.calls[0][2]).toMatchObject({
      role: "orders_admin", status: "disabled", universityId: "uni-a",
    });

    const reset = await app.request("/orders-admins/oa1/reset-password", {
      method: "POST",
      headers: { "X-Role": "super_admin" },
    }, env);
    expect(reset.status).toBe(200);
    const password = ((await reset.json()) as any).data.temporaryPassword;
    expect((resetAuthPassword as any).mock.calls[0][2]).toBe(password);
  });

  it("denies orders_admin access to non-order admin modules", async () => {
    const listings = await app.request("/listings", {}, env,);
    // The previous request used the default platform_admin role; now restrict it.
    const denied = await app.request("/listings", {
      headers: { "X-Role": "orders_admin" },
    }, env);
    expect(listings.status).toBe(200);
    expect(denied.status).toBe(403);
  });
});

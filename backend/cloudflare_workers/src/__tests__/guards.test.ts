import { describe, expect, it, vi } from "vitest";

const getDocumentMock = vi.hoisted(() => vi.fn());
const listDocumentsMock = vi.hoisted(
  () => vi.fn(async (): Promise<Array<Record<string, any>>> => []),
);
const verifyTokenMock = vi.hoisted(() => vi.fn());
vi.mock("../services/firestoreDocs", () => ({
  getDocument: getDocumentMock,
  listDocuments: listDocumentsMock,
}));
vi.mock("../security/firebaseAuth", () => ({ verifyFirebaseIdToken: verifyTokenMock }));
import type { Env, AuthedUser, Variables } from "../types";
import {
  ADMIN_ROLES,
  ORDERS_ADMIN_ROLES,
  assertProviderCategory,
  assertProviderCategoryAssignment,
  assertUniversityScope,
  authMiddleware,
  canonicalServiceKey,
  isPlatformRole,
  requireActiveProvider,
  requireAdminRoles,
  requirePermission,
  requireRole,
  requireSuperAdmin,
  resolveProviderServiceKeys,
} from "../middleware/auth";
import { isAllowedOrigin, resolveCorsOrigin } from "../security/cors";

const env = {
  ENVIRONMENT: "test",
  FIREBASE_PROJECT_ID: "uniqalbi-dev",
  FIREBASE_HOSTING_SITES: "uniqalbi-student-dev,uniqalbi-admin-dev,uniqalbi-provider-dev",
  ALLOWED_ORIGINS: "https://admin.example.com",
} as Env;

function user(role: string, universityId: string | null = "uni-a", permissions: string[] = []): AuthedUser {
  return { uid: "u1", email: "u@example.com", role, universityId, permissions, rawToken: "jwt" };
}

function context(value: AuthedUser) {
  const store: Partial<Variables> = { user: value };
  return {
    env,
    get: (k: keyof Variables) => store[k],
    set: (k: keyof Variables, v: unknown) => { (store as any)[k] = v; },
  } as any;
}

describe("role and scope guards", () => {
  it("allows only listed roles", async () => {
    const c = context(user("student"));
    let called = false;
    await expect(requireRole("super_admin", "platform_admin")(c, async () => { called = true; }))
      .rejects.toMatchObject({ code: "FORBIDDEN" });
    expect(called).toBe(false);
    const admin = context(user("platform_admin"));
    await expect(requireAdminRoles("super_admin", "platform_admin")(admin, async () => {})).resolves.toBeUndefined();
    await expect(requireSuperAdmin()(admin, async () => {})).rejects.toMatchObject({ code: "FORBIDDEN" });
  });

  it("honours permissions with a super-admin override", async () => {
    await expect(
      requirePermission("users.write")(context(user("content_moderator")), async () => {}),
    ).rejects.toMatchObject({ code: "FORBIDDEN" });
    await expect(
      requirePermission("users.write")(context(user("content_moderator", "uni-a", ["users.write"])), async () => {}),
    ).resolves.toBeUndefined();
    await expect(
      requirePermission("users.write")(context(user("super_admin")), async () => {}),
    ).resolves.toBeUndefined();
  });

  it("rejects cross-university access for scoped roles", () => {
    expect(() => assertUniversityScope(user("university_admin"), "uni-a")).not.toThrow();
    expect(() => assertUniversityScope(user("university_admin"), "uni-b")).toThrow(/Cross-university/);
    expect(() => assertUniversityScope(user("student", null), null)).toThrow(/No university/);
    expect(() => assertUniversityScope(user("platform_admin"), "uni-b")).not.toThrow();
  });

  it("validates provider category assignment", () => {
    const profile = {
      uid: "u1", email: null, displayName: "", universityId: "uni-a",
      serviceCategoryKeys: ["food"], serviceCategoryIds: [], status: "active", approved: true,
    };
    expect(() => assertProviderCategory(profile, "food")).not.toThrow();
    expect(() => assertProviderCategory(profile, "transport")).toThrow(/not assigned/);
  });

  it("accepts serviceCategoryIds and canonical catalog aliases without broadening access", () => {
    const byIds = {
      uid: "u1", email: null, displayName: "", universityId: "uni-a",
      serviceCategoryKeys: [], serviceCategoryIds: ["food"], status: "active", approved: true,
    };
    const housing = { ...byIds, serviceCategoryKeys: ["housing"], serviceCategoryIds: [] };
    expect(canonicalServiceKey("housing")).toBe("accommodation");
    expect(canonicalServiceKey("HEALTH")).toBe("healthcare");
    expect(() => assertProviderCategory(byIds, "food")).not.toThrow();
    expect(() => assertProviderCategory(byIds, "jobs")).toThrow(/not assigned/);
    expect(() => assertProviderCategory(housing, "accommodation")).not.toThrow();
  });

  it("maps real category document ids only when they are assigned", async () => {
    const c = context(user("provider"));
    (c as any).set("providerProfile", {
      uid: "u1", email: null, displayName: "", universityId: "uni-a",
      serviceCategoryKeys: [], serviceCategoryIds: ["cat-food"], status: "active", approved: true,
    });
    listDocumentsMock.mockResolvedValue([
      { id: "cat-food", key: "food", status: "active" },
      { id: "cat-jobs", key: "jobs", status: "active" },
    ]);
    await expect(resolveProviderServiceKeys(c as any)).resolves.toEqual(["food"]);
    await expect(assertProviderCategoryAssignment(c as any, "food")).resolves.toBeUndefined();
    await expect(assertProviderCategoryAssignment(c as any, "jobs")).rejects.toMatchObject({
      code: "FORBIDDEN",
    });
  });

  it("requires an active and approved provider profile", async () => {
    const active = {
      uid: "u1", email: "u@example.com", displayName: "Provider", universityId: "uni-a",
      serviceCategoryKeys: ["food"], serviceCategoryIds: [], status: "active", approved: true,
    };
    getDocumentMock.mockResolvedValueOnce(null);
    await expect(requireActiveProvider(context(user("provider")), async () => {}))
      .rejects.toMatchObject({ code: "FORBIDDEN" });
    getDocumentMock.mockResolvedValueOnce({ ...active, approved: false });
    await expect(requireActiveProvider(context(user("provider")), async () => {}))
      .rejects.toMatchObject({ code: "FORBIDDEN" });
    getDocumentMock.mockResolvedValueOnce(active);
    const c = context(user("provider"));
    await expect(requireActiveProvider(c, async () => {})).resolves.toBeUndefined();
    expect((c.get("providerProfile") as any).uid).toBe("u1");
  });

  it("lists all contract admin roles without the restricted orders role", () => {
    expect([...ADMIN_ROLES]).toEqual([
      "super_admin", "platform_admin", "university_admin", "operations_manager",
      "finance_manager", "content_moderator", "customer_support_agent",
    ]);
    expect([...ORDERS_ADMIN_ROLES]).toEqual(["orders_admin"]);
    expect([...ADMIN_ROLES]).not.toContain("orders_admin");
    expect(isPlatformRole("orders_admin")).toBe(false);
  });

  it("rejects suspended and disabled profiles during authentication", async () => {
    const suspended = context(user("student"));
    (suspended as any).req = { header: () => "Bearer token" };
    verifyTokenMock.mockResolvedValueOnce({ uid: "u1", role: "student", status: "suspended" });
    await expect(authMiddleware(suspended, async () => {}))
      .rejects.toMatchObject({ code: "FORBIDDEN" });

    const disabled = context(user("student"));
    (disabled as any).req = { header: () => "Bearer token" };
    verifyTokenMock.mockResolvedValueOnce({ uid: "u1", role: "student" });
    getDocumentMock.mockResolvedValueOnce({ role: "student", status: "disabled" });
    await expect(authMiddleware(disabled, async () => {}))
      .rejects.toMatchObject({ code: "FORBIDDEN" });
  });
});

describe("CORS allowlist", () => {
  it("permits hosting, localhost and configured origins only", () => {
    expect(isAllowedOrigin("https://uniqalbi-dev.web.app", env)).toBe(true);
    expect(isAllowedOrigin("https://uniqalbi-dev.firebaseapp.com", env)).toBe(true);
    // Deployed Firebase Hosting targets are named per app, not after the project.
    expect(isAllowedOrigin("https://uniqalbi-student-dev.web.app", env)).toBe(true);
    expect(isAllowedOrigin("https://uniqalbi-admin-dev.firebaseapp.com", env)).toBe(true);
    expect(isAllowedOrigin("https://uniqalbi-provider-dev.web.app", env)).toBe(true);
    expect(isAllowedOrigin("http://localhost:5173", env)).toBe(true);
    expect(isAllowedOrigin("https://admin.example.com", env)).toBe(true);
    expect(isAllowedOrigin("https://evil.example.com", env)).toBe(false);
    expect(isAllowedOrigin("https://uniqalbi-student-dev.evil.example.com", env)).toBe(false);
    expect(isAllowedOrigin(undefined, env)).toBe(false);
    expect(resolveCorsOrigin("https://evil.example.com", env)).toBeNull();
    expect(resolveCorsOrigin("https://uniqalbi-admin-dev.web.app", env))
      .toBe("https://uniqalbi-admin-dev.web.app");
  });
});

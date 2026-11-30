// src/middleware/auth.ts
// Token verification plus server-side role/permission/university enforcement.
// Custom claims are authoritative; a privileged Firestore users/{uid} read is
// the fallback for accounts whose claims have not been provisioned yet.
import type { Context, Next } from "hono";
import type { Env, Variables, AuthedUser, ProviderProfile } from "../types";
import { Errors } from "../types";
import { verifyFirebaseIdToken } from "../security/firebaseAuth";
import { isSupportedServiceKey } from "../services/catalog";
import { getDocument, listDocuments } from "../services/firestoreDocs";

export const ADMIN_ROLES = [
  "super_admin",
  "platform_admin",
  "university_admin",
  "operations_manager",
  "finance_manager",
  "content_moderator",
  "customer_support_agent",
] as const;
export const PLATFORM_ROLES = ["super_admin", "platform_admin"] as const;
export const SUPER_ROLES = ["super_admin"] as const;
export const PRIVILEGED_ROLES = ["super_admin", "platform_admin", "university_admin"] as const;
/**
 * Orders staff are intentionally NOT part of ADMIN_ROLES: they may only reach
 * the unified orders endpoints, never the rest of the admin modules.
 */
export const ORDERS_ADMIN_ROLES = ["orders_admin"] as const;
export const ALL_ROLES = [...ADMIN_ROLES, ...ORDERS_ADMIN_ROLES, "student", "provider"] as const;

/** Roles that may see every university's data. */
export function isPlatformRole(role: string): boolean {
  return role === "super_admin" || role === "platform_admin";
}

const INACTIVE_STATUSES = new Set(["suspended", "disabled", "deleted", "inactive"]);

function assertActiveStatus(status?: string | null): void {
  if (status && INACTIVE_STATUSES.has(status.toLowerCase())) {
    throw Errors.forbidden("Account is not active");
  }
}

type AppContext = Context<{ Bindings: Env; Variables: Variables }>;
interface Profile {
  role: string;
  universityId: string | null;
  permissions: string[];
  status?: string | null;
}

function asString(value: unknown): string | null {
  return typeof value === "string" && value ? value : null;
}

function asStringArray(value: unknown): string[] {
  return Array.isArray(value)
    ? value.filter((v): v is string => typeof v === "string" && Boolean(v))
    : [];
}

function profileFromClaims(claims: Record<string, unknown>): Profile | null {
  const role = asString(claims.role);
  if (!role) return null;
  return {
    role,
    universityId: asString(claims.universityId),
    permissions: asStringArray(claims.permissions),
    status: asString(claims.status),
  };
}

function profileFromDoc(doc: Record<string, any> | null): Profile | null {
  if (!doc) return null;
  return {
    role: asString(doc.role) ?? "student",
    universityId: asString(doc.universityId),
    permissions: asStringArray(doc.permissions),
    status: asString(doc.status),
  };
}

/** Firestore fallback read using the caller's own token (rules permit owner read). */
async function fetchUserDocWithToken(projectId: string, uid: string, idToken: string) {
  const url = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents/users/${encodeURIComponent(uid)}`;
  const res = await fetch(url, { headers: { Authorization: `Bearer ${idToken}` } });
  if (!res.ok) return null;
  const data = (await res.json()) as { fields?: Record<string, any> };
  const f = data.fields ?? {};
  return {
    role: asString(f.role?.stringValue) ?? "student",
    universityId: asString(f.universityId?.stringValue),
    permissions: asStringArray(f.permissions?.arrayValue?.values?.map((v: any) => v?.stringValue)),
    status: asString(f.status?.stringValue),
  } satisfies Profile;
}

export async function getUserDoc(env: Env, uid: string): Promise<Record<string, any> | null> {
  return getDocument(env, `users/${encodeURIComponent(uid)}`);
}

export async function getProviderProfile(
  env: Env,
  uid: string,
): Promise<ProviderProfile | null> {
  const doc = await getDocument(env, `provider_profiles/${encodeURIComponent(uid)}`);
  if (!doc || asString(doc.uid) !== uid) return null;
  return {
    uid,
    email: asString(doc.email),
    displayName: asString(doc.displayName) ?? "",
    universityId: asString(doc.universityId),
    serviceCategoryKeys: asStringArray(doc.serviceCategoryKeys),
    serviceCategoryIds: asStringArray(doc.serviceCategoryIds),
    status: asString(doc.status) ?? "pending",
    approved: doc.approved === true,
  };
}

export async function authMiddleware(c: AppContext, next: Next) {
  const header = c.req.header("Authorization");
  if (!header?.startsWith("Bearer ")) throw Errors.unauthorized();
  const token = header.slice(7).trim();
  if (!token) throw Errors.unauthorized();

  let decoded;
  try {
    decoded = await verifyFirebaseIdToken(token, c.env.FIREBASE_PROJECT_ID);
  } catch {
    throw Errors.unauthorized("Invalid or expired token");
  }

  const claims = decoded as unknown as Record<string, unknown>;
  let profile = profileFromClaims(claims);
  if (!profile || !profile.role) {
    // Claims missing (older accounts): read the authoritative Firestore doc via
    // the service account, then fall back to an owner-authenticated read.
    try {
      profile = profileFromDoc(await getUserDoc(c.env, decoded.uid));
    } catch {
      profile = null;
    }
    if (!profile) {
      try {
        profile = await fetchUserDocWithToken(c.env.FIREBASE_PROJECT_ID, decoded.uid, token);
      } catch {
        profile = null;
      }
    }
  }
  profile ??= { role: "student", universityId: null, permissions: [] };

  // Suspended/disabled accounts must not retain access through a stale token.
  // Claims are authoritative but older accounts omit `status`, so fall back to
  // a best-effort read of the caller's own user document.
  assertActiveStatus(profile.status);
  if (!profile.status) {
    let doc: Record<string, any> | null = null;
    try {
      doc = await getUserDoc(c.env, decoded.uid);
    } catch {
      // The verified claims remain authoritative when the profile is unreadable.
    }
    assertActiveStatus(asString(doc?.status));
  }

  const user: AuthedUser = {
    uid: decoded.uid,
    email: decoded.email,
    role: profile.role,
    universityId: profile.universityId,
    permissions: profile.permissions,
    rawToken: token,
  };
  c.set("user", user);
  await next();
}

export function requireRole(...roles: string[]) {
  return async (c: AppContext, next: Next) => {
    const user = c.get("user");
    if (!user || !roles.includes(user.role)) throw Errors.forbidden();
    await next();
  };
}

export function requireAdminRoles(...roles: string[]) {
  const allowed = roles.length > 0 ? roles : [...ADMIN_ROLES];
  return requireRole(...allowed);
}

export function requireSuperAdmin() {
  return requireRole(...SUPER_ROLES);
}

export function requirePermission(...perms: string[]) {
  return async (c: AppContext, next: Next) => {
    const user = c.get("user");
    if (!user) throw Errors.unauthorized();
    if (user.role === "super_admin") {
      await next();
      return;
    }
    if (!perms.every((p) => user.permissions.includes(p))) throw Errors.forbidden();
    await next();
  };
}

export function requireUniversityScope() {
  return async (c: AppContext, next: Next) => {
    const user = c.get("user");
    assertUniversityScope(user);
    await next();
  };
}

/** Assert that a non-platform user is scoped to `targetUniversityId`. */
export function assertUniversityScope(
  user: AuthedUser,
  targetUniversityId?: string | null,
): void {
  if (user.role === "super_admin" || user.role === "platform_admin") return;
  if (!user.universityId) throw Errors.forbidden("No university scope");
  if (targetUniversityId && targetUniversityId !== user.universityId) {
    throw Errors.forbidden("Cross-university access denied");
  }
}

/** Provider mutations additionally require an active, approved provider profile. */
export async function requireActiveProvider(c: AppContext, next: Next) {
  const user = c.get("user");
  if (!user || user.role !== "provider") throw Errors.forbidden("Provider role required");
  const profile = await getProviderProfile(c.env, user.uid);
  if (!profile || profile.status !== "active" || profile.approved !== true) {
    throw Errors.forbidden("Provider account is not active and approved");
  }
  if (profile.universityId && user.universityId && profile.universityId !== user.universityId) {
    throw Errors.forbidden("Provider university mismatch");
  }
  c.set("providerProfile", profile);
  await next();
}

/** Public catalog aliases must not create false denials for the same service. */
export function canonicalServiceKey(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const key = value.trim().toLowerCase();
  if (!key) return null;
  if (key === "housing") return "accommodation";
  if (key === "health") return "healthcare";
  return key;
}

/**
 * Providers may be assigned by catalog key or by the real
 * `service_categories` document id. Accept both arrays; arbitrary document ids
 * are resolved separately via `resolveProviderServiceKeys`.
 */
export function providerCategoryValues(profile: ProviderProfile): string[] {
  const values = new Set<string>();
  for (const raw of [...profile.serviceCategoryKeys, ...profile.serviceCategoryIds]) {
    const key = canonicalServiceKey(raw);
    if (key) values.add(key);
  }
  return [...values];
}

/** Synchronous assignment check for values that are already service keys. */
export function assertProviderCategory(profile: ProviderProfile, serviceKey: string): void {
  const key = canonicalServiceKey(serviceKey);
  if (!key) throw Errors.validation("Invalid service category");
  const allowed = providerCategoryValues(profile).filter((value) => isSupportedServiceKey(value));
  if (!allowed.includes(key)) {
    throw Errors.forbidden(`Provider is not assigned to ${serviceKey}`);
  }
}

function providerFromContext(c: AppContext): ProviderProfile {
  const value = c.get("providerProfile") as ProviderProfile | undefined;
  if (!value) throw Errors.forbidden("Provider profile unavailable");
  return value;
}

/**
 * Resolve every assignment to a canonical, supported service key. Assignment
 * ids that are real Firestore document ids are mapped through the catalogue;
 * unknown ids are ignored so an assignment can never broaden access.
 */
export async function resolveProviderServiceKeys(c: AppContext): Promise<string[]> {
  const profile = providerFromContext(c);
  const values = providerCategoryValues(profile);
  const keys = new Set(values.filter((value) => isSupportedServiceKey(value)));
  if (keys.size === values.length) return [...keys];

  // Some deployments store opaque service_categories document ids rather than
  // keys. Map only ids that are actually assigned to this provider.
  const assigned = new Set(values);
  try {
    const docs = await listDocuments(c.env, "service_categories?pageSize=500");
    for (const doc of docs) {
      const docId = String(doc.id ?? "");
      const docKey = canonicalServiceKey(doc.key ?? doc.id);
      if (!docKey || !isSupportedServiceKey(docKey)) continue;
      if (assigned.has(docId) || assigned.has(docKey)) keys.add(docKey);
    }
  } catch {
    // A catalogue read failure is a denial, never a grant, for opaque ids.
  }
  return [...keys];
}

/**
 * Full assignment check used by mutations. `categoryId` is optional; when it
 * names a real service_categories document it must belong to the assigned
 * service key.
 */
export async function assertProviderCategoryAssignment(
  c: AppContext,
  serviceKey: string,
  categoryId?: string | null,
): Promise<void> {
  const key = canonicalServiceKey(serviceKey);
  if (!key || !isSupportedServiceKey(key)) {
    throw Errors.validation("Invalid service category");
  }
  const keys = await resolveProviderServiceKeys(c);
  if (keys.includes(key)) return;

  if (categoryId) {
    const profile = providerFromContext(c);
    const assigned = new Set(providerCategoryValues(profile));
    const docs = await listDocuments(c.env, "service_categories?pageSize=500").catch(() => []);
    const match = docs.some((doc) => {
      if (String(doc.id ?? "") !== categoryId) return false;
      const docKey = canonicalServiceKey(doc.key ?? doc.id);
      return docKey === key && (assigned.has(categoryId) || assigned.has(docKey ?? ""));
    });
    if (match) return;
  }
  throw Errors.forbidden(`Provider is not assigned to ${serviceKey}`);
}

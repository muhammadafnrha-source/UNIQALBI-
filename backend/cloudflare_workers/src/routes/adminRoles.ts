// Role/permission management. The Admin Dashboard calls PATCH /admin/roles with
// a plain { userId, role, permissions } body; GET /admin/roles returns user
// documents so the roles page can render assignable users.
//
// Privileged role changes require a super admin, all changes are audited and
// mirrored into Firebase custom claims.
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import {
  ALL_ROLES,
  assertUniversityScope,
  requireAdminRoles,
} from "../middleware/auth";
import { setCustomClaims } from "../services/adminAuth";
import {
  auditMutation,
  getDocument,
  listDocuments,
  patchDocument,
} from "../services/firestoreDocs";

export const adminRoleRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
adminRoleRoutes.use("*", requireAdminRoles("super_admin", "platform_admin", "university_admin"));

const PRIVILEGED_ROLES = new Set(["super_admin", "platform_admin"]);
const DEFAULT_ROLES = [...ALL_ROLES].map((role) => ({
  id: role,
  key: role,
  name: role.replace(/_/g, " "),
  status: "active",
  permissions: role === "super_admin" ? ["*"] : [],
}));

const rolePatchSchema = z.object({
  permissions: z.array(z.string().regex(/^[a-z][a-z0-9_.:-]*$/)).max(100).optional(),
  description: z.string().max(500).optional(),
  status: z.enum(["active", "inactive"]).optional(),
});

const assignSchema = z.object({
  userId: z.string().min(1).max(128).optional(),
  role: z.enum(ALL_ROLES).optional(),
  permissions: z.union([z.record(z.unknown()), z.array(z.string().min(1))]).optional(),
  universityId: z.string().min(1).max(128).nullable().optional(),
  status: z.enum(["active", "inactive", "suspended"]).optional(),
});

/** The dashboard sends `{ moderation: true }`; claims/rules use string arrays. */
function normalizePermissions(raw: unknown): string[] {
  if (Array.isArray(raw)) {
    return [...new Set(raw.filter((v): v is string => typeof v === "string" && Boolean(v)))];
  }
  if (raw && typeof raw === "object") {
    return Object.entries(raw as Record<string, unknown>)
      .filter(([, value]) => value === true || value === "true")
      .map(([key]) => key);
  }
  return [];
}

function assertPermissionGrant(user: { role: string }, permissions: string[]): void {
  if (
    user.role !== "super_admin" &&
    permissions.some((p) => p === "*" || p.startsWith("admin."))
  ) {
    throw Errors.forbidden("Only a super admin may grant privileged permissions");
  }
}

function assertRoleGrant(user: { role: string }, role?: string): void {
  if (role && PRIVILEGED_ROLES.has(role) && user.role !== "super_admin") {
    throw Errors.forbidden("Only a super admin may assign privileged roles");
  }
}

async function assignRole(c: any, uid: string, raw: unknown) {
  const user = c.get("user");
  const parsed = assignSchema.safeParse(raw);
  if (!parsed.success) throw Errors.validation("Invalid role assignment", parsed.error.flatten());
  const body = parsed.data;
  const permissions = body.permissions === undefined ? undefined : normalizePermissions(body.permissions);
  assertRoleGrant(user, body.role);
  assertPermissionGrant(user, permissions ?? []);

  const current = await getDocument(c.env, `users/${encodeURIComponent(uid)}`);
  if (!current) throw Errors.notFound("User not found");
  const targetUniversity = body.universityId === undefined
    ? ((current.universityId as string | undefined) ?? null)
    : body.universityId;
  assertUniversityScope(user, targetUniversity ?? undefined);
  if (user.role === "university_admin") {
    assertUniversityScope(user, (current.universityId as string | undefined) ?? null);
  }

  const role = body.role ?? ((current.role as string | undefined) ?? "student");
  const nextPermissions = permissions ??
    (Array.isArray(current.permissions) ? (current.permissions as string[]) : []);
  const now = new Date().toISOString();
  const values: Record<string, unknown> = {
    role,
    permissions: nextPermissions,
    universityId: targetUniversity,
    ...(body.status ? { status: body.status } : {}),
    updatedBy: user.uid,
    updatedAt: now,
  };
  await patchDocument(c.env, `users/${encodeURIComponent(uid)}`, values);
  await setCustomClaims(c.env, uid, {
    role,
    permissions: nextPermissions,
    ...(targetUniversity ? { universityId: targetUniversity } : {}),
  });
  await auditMutation(c.env, user, "role.assign", "user", uid, {
    role,
    permissions: nextPermissions.join(","),
    universityId: String(targetUniversity ?? ""),
  });
  return c.json({ data: { uid, id: uid, ...values } });
}

/** User list consumed by the Admin Dashboard roles page. */
adminRoleRoutes.get("/", async (c) => {
  const user = c.get("user");
  const docs = await listDocuments(c.env, "users?pageSize=500");
  const data = docs
    .filter((d) => {
      if (user.role === "super_admin" || user.role === "platform_admin") return true;
      return !d.universityId || d.universityId === user.universityId;
    })
    .map((d) => ({
      uid: d.uid ?? d.id,
      id: d.id,
      email: d.email ?? null,
      displayName: d.displayName ?? "",
      role: d.role ?? "student",
      permissions: d.permissions ?? [],
      universityId: d.universityId ?? null,
      status: d.status ?? "active",
    }));
  return c.json({ data });
});

/** Role/permission definitions remain available to older admin tooling. */
adminRoleRoutes.get("/definitions", async (c) => {
  const [roles, permissions] = await Promise.all([
    listDocuments(c.env, "roles?pageSize=300"),
    listDocuments(c.env, "permissions?pageSize=300"),
  ]);
  const merged: any[] = DEFAULT_ROLES.map((base) => {
    const stored = roles.find((r) => r.id === base.id || r.key === base.key);
    return stored ? { ...base, ...stored } : base;
  });
  for (const role of roles) {
    if (!merged.some((m) => m.id === role.id)) merged.push(role);
  }
  return c.json({ data: { roles: merged, permissions } });
});

// Exact Admin Dashboard contract.
adminRoleRoutes.patch("/", async (c) => {
  const raw = await c.req.json().catch(() => null);
  const parsed = idSchemaForUser.safeParse(raw);
  if (!parsed.success) throw Errors.validation("A userId is required");
  return assignRole(c, parsed.data.userId, raw);
});

const idSchemaForUser = z.object({ userId: z.string().min(1).max(128) });

adminRoleRoutes.patch("/users/:uid", async (c) => assignRole(c, c.req.param("uid"), await c.req.json()));

adminRoleRoutes.patch("/:key", async (c) => {
  const user = c.get("user");
  const key = c.req.param("key");
  const parsed = rolePatchSchema.safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid role update", parsed.error.flatten());
  if (PRIVILEGED_ROLES.has(key) && user.role !== "super_admin") {
    throw Errors.forbidden("Only a super admin may modify privileged roles");
  }
  assertPermissionGrant(user, parsed.data.permissions ?? []);
  const current = (await getDocument(c.env, `roles/${encodeURIComponent(key)}`)) ?? {};
  const values: Record<string, unknown> = {
    key,
    ...parsed.data,
    updatedBy: user.uid,
    updatedAt: new Date().toISOString(),
  };
  await patchDocument(c.env, `roles/${encodeURIComponent(key)}`, values);
  await auditMutation(c.env, user, "role.update", "role", key, {
    fields: Object.keys(parsed.data).join(","),
  });
  return c.json({ data: { id: key, ...current, ...values } });
});

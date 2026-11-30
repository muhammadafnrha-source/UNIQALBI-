// Lifecycle for the restricted `orders_admin` role. Guarded by super admin only;
// credentials are returned once and never persisted in Firestore or audit logs.
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import { requireSuperAdmin } from "../middleware/auth";
import { validateUniversity } from "../services/catalog";
import {
  createAuthUser,
  disableAuthUser,
  resetAuthPassword,
  setCustomClaims,
} from "../services/adminAuth";
import {
  auditMutation,
  createDocument,
  getDocument,
  listDocuments,
  patchDocument,
} from "../services/firestoreDocs";

export const adminOrdersAdminRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
adminOrdersAdminRoutes.use("*", requireSuperAdmin());

const createSchema = z.object({
  email: z.string().email().max(254),
  displayName: z.string().min(1).max(80),
  universityId: z.string().min(1).max(128),
  phone: z.string().max(20).optional(),
  temporaryPassword: z.string().min(8).max(128).optional(),
});

const patchSchema = z.object({
  displayName: z.string().min(1).max(80).optional(),
  phone: z.string().max(20).nullable().optional(),
  universityId: z.string().min(1).max(128).optional(),
  status: z.enum(["active", "inactive", "suspended", "disabled"]).optional(),
});

function generateTemporaryPassword(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  const hex = Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
  return `Qa1!${hex}Zz?`;
}

async function requireOrdersAdmin(env: Env, uid: string): Promise<Record<string, any>> {
  const doc = await getDocument(env, `users/${encodeURIComponent(uid)}`);
  if (!doc || doc.role !== "orders_admin") throw Errors.notFound("Orders admin not found");
  return doc;
}

adminOrdersAdminRoutes.post("/", async (c) => {
  const user = c.get("user");
  const parsed = createSchema.safeParse(await c.req.json().catch(() => null));
  if (!parsed.success) throw Errors.validation("Invalid orders admin", parsed.error.flatten());
  const body = parsed.data;
  await validateUniversity(c.env, body.universityId);

  const temporaryPassword = body.temporaryPassword ?? generateTemporaryPassword();
  const auth = await createAuthUser(c.env, {
    email: body.email,
    password: temporaryPassword,
    displayName: body.displayName,
    emailVerified: false,
  });
  const uid = auth.uid;
  await setCustomClaims(c.env, uid, {
    role: "orders_admin",
    universityId: body.universityId,
    permissions: [],
    status: "active",
  });

  const now = new Date().toISOString();
  await createDocument(c.env, "users", uid, {
    uid,
    email: body.email,
    displayName: body.displayName,
    phone: body.phone ?? null,
    role: "orders_admin",
    universityId: body.universityId,
    permissions: [],
    status: "active",
    createdBy: user.uid,
    createdAt: now,
    updatedAt: now,
  });
  await auditMutation(c.env, user, "orders_admin.create", "user", uid, {
    universityId: body.universityId,
  });

  // One-time credential: never written to Firestore or audit details.
  return c.json(
    {
      data: {
        uid,
        role: "orders_admin",
        universityId: body.universityId,
        status: "active",
        temporaryPassword,
      },
    },
    201,
  );
});

adminOrdersAdminRoutes.get("/", async (c) => {
  const universityId = c.req.query("universityId");
  const docs = await listDocuments(c.env, "users?pageSize=500");
  const data = docs
    .filter((doc) => doc.role === "orders_admin")
    .filter((doc) => !universityId || doc.universityId === universityId)
    .map((doc) => ({
      uid: doc.uid ?? doc.id,
      email: doc.email ?? null,
      displayName: doc.displayName ?? "",
      phone: doc.phone ?? null,
      universityId: doc.universityId ?? null,
      role: "orders_admin",
      permissions: doc.permissions ?? [],
      status: doc.status ?? "active",
      createdAt: doc.createdAt ?? null,
      updatedAt: doc.updatedAt ?? null,
    }));
  return c.json({ data });
});

adminOrdersAdminRoutes.get("/:uid", async (c) => {
  const doc = await requireOrdersAdmin(c.env, c.req.param("uid"));
  return c.json({ data: doc });
});

adminOrdersAdminRoutes.patch("/:uid", async (c) => {
  const user = c.get("user");
  const uid = c.req.param("uid");
  const current = await requireOrdersAdmin(c.env, uid);
  const parsed = patchSchema.safeParse(await c.req.json().catch(() => null));
  if (!parsed.success) throw Errors.validation("Invalid orders admin update", parsed.error.flatten());
  const body = parsed.data;
  const universityId = body.universityId ?? (current.universityId as string | undefined);
  if (!universityId) throw Errors.validation("orders_admin requires a universityId");
  if (body.universityId) await validateUniversity(c.env, universityId);

  const status = body.status ?? ((current.status as string | undefined) ?? "active");
  const permissions = Array.isArray(current.permissions) ? (current.permissions as string[]) : [];
  const now = new Date().toISOString();
  await patchDocument(c.env, `users/${encodeURIComponent(uid)}`, {
    ...(body.displayName ? { displayName: body.displayName } : {}),
    ...(body.phone !== undefined ? { phone: body.phone } : {}),
    universityId,
    permissions,
    status,
    updatedBy: user.uid,
    updatedAt: now,
  });
  await setCustomClaims(c.env, uid, {
    role: "orders_admin",
    universityId,
    permissions,
    status,
  });
  if (status === "disabled" || status === "suspended") {
    await disableAuthUser(c.env, uid);
  }
  await auditMutation(c.env, user, "orders_admin.update", "user", uid, {
    status,
    universityId,
  });
  return c.json({ data: { uid, role: "orders_admin", universityId, status } });
});

adminOrdersAdminRoutes.post("/:uid/reset-password", async (c) => {
  const user = c.get("user");
  const uid = c.req.param("uid");
  await requireOrdersAdmin(c.env, uid);
  const parsed = z
    .object({ temporaryPassword: z.string().min(8).max(128).optional() })
    .safeParse(await c.req.json().catch(() => ({})));
  if (!parsed.success) throw Errors.validation("Invalid temporary password", parsed.error.flatten());
  const temporaryPassword = parsed.data.temporaryPassword ?? generateTemporaryPassword();
  await resetAuthPassword(c.env, uid, temporaryPassword);
  await auditMutation(c.env, user, "orders_admin.password.reset", "user", uid);
  return c.json({ data: { uid, passwordReset: true, temporaryPassword } });
});

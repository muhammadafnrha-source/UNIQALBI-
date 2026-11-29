// Admin provider lifecycle. Auth users are created/updated through Firebase
// Auth; credentials never touch Firestore.
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import { assertUniversityScope, requireAdminRoles } from "../middleware/auth";
import { validateServiceCategoryKeys, validateUniversity } from "../services/catalog";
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

export const adminProviderRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

adminProviderRoutes.use("*", requireAdminRoles("super_admin", "platform_admin", "university_admin"));

const createSchema = z.object({
  email: z.string().email().max(254),
  temporaryPassword: z.string().min(8).max(128),
  displayName: z.string().min(1).max(80),
  phone: z.string().max(20).optional(),
  universityId: z.string().min(1).max(128),
  serviceCategoryKeys: z.array(z.string().min(1)).min(1).max(20),
});

const patchSchema = z.object({
  displayName: z.string().min(1).max(80).optional(),
  phone: z.string().max(20).nullable().optional(),
  universityId: z.string().min(1).max(128).optional(),
  serviceCategoryKeys: z.array(z.string().min(1)).min(1).max(20).optional(),
  status: z.enum(["active", "inactive", "suspended", "disabled", "pending"]).optional(),
  approved: z.boolean().optional(),
  approve: z.boolean().optional(),
  suspend: z.boolean().optional(),
  enable: z.boolean().optional(),
});

async function requireProvider(uid: string, env: Env) {
  const profile = await getDocument(env, `provider_profiles/${encodeURIComponent(uid)}`);
  if (!profile) throw Errors.notFound("Provider not found");
  return profile;
}

adminProviderRoutes.get("/", async (c) => {
  const q = c.req.query("universityId");
  const status = c.req.query("status");
  const user = c.get("user");
  assertUniversityScope(user, q ?? undefined);
  const profiles = await listDocuments(c.env, "provider_profiles?pageSize=500");
  const data = profiles
    .filter((p) => !q || p.universityId === q)
    .filter((p) => !status || p.status === status)
    .map((p) => ({
      uid: p.uid ?? p.id,
      email: p.email ?? null,
      displayName: p.displayName ?? "",
      phone: p.phone ?? null,
      universityId: p.universityId ?? null,
      serviceCategoryKeys: p.serviceCategoryKeys ?? [],
      serviceCategoryIds: p.serviceCategoryIds ?? [],
      status: p.status ?? "pending",
      approved: p.approved === true,
      createdAt: p.createdAt ?? null,
      updatedAt: p.updatedAt ?? null,
    }));
  return c.json({ data });
});

adminProviderRoutes.get("/:uid", async (c) => {
  const profile = await requireProvider(c.req.param("uid"), c.env);
  assertUniversityScope(c.get("user"), profile.universityId ?? null);
  return c.json({ data: profile });
});

adminProviderRoutes.post("/", async (c) => {
  const user = c.get("user");
  const parsed = createSchema.safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid provider", parsed.error.flatten());
  const body = parsed.data;
  assertUniversityScope(user, body.universityId);
  await validateUniversity(c.env, body.universityId);
  const { keys, ids } = await validateServiceCategoryKeys(c.env, body.serviceCategoryKeys);

  const auth = await createAuthUser(c.env, {
    email: body.email,
    password: body.temporaryPassword,
    displayName: body.displayName,
    emailVerified: false,
  });
  const uid = auth.uid;
  // Custom claims are the primary role source for the Worker auth middleware.
  await setCustomClaims(c.env, uid, {
    role: "provider",
    universityId: body.universityId,
    serviceCategoryKeys: keys,
  });

  const now = new Date().toISOString();
  await createDocument(c.env, "users", uid, {
    uid,
    email: body.email,
    displayName: body.displayName,
    phone: body.phone ?? null,
    role: "provider",
    status: "active",
    universityId: body.universityId,
    serviceCategoryKeys: keys,
    serviceCategoryIds: ids,
    createdBy: user.uid,
    createdAt: now,
    updatedAt: now,
  });
  await createDocument(c.env, "provider_profiles", uid, {
    uid,
    email: body.email,
    displayName: body.displayName,
    phone: body.phone ?? null,
    universityId: body.universityId,
    serviceCategoryKeys: keys,
    serviceCategoryIds: ids,
    status: "pending",
    approved: false,
    createdBy: user.uid,
    createdAt: now,
    updatedAt: now,
  });
  await auditMutation(c.env, user, "provider.create", "provider", uid, {
    universityId: body.universityId,
    fields: keys.join(","),
  });
  // Return the one-time credential exactly once; never persist it.
  return c.json(
    {
      data: {
        uid,
        status: "pending",
        approved: false,
        temporaryPassword: body.temporaryPassword,
      },
    },
    201,
  );
});

adminProviderRoutes.patch("/:uid", async (c) => {
  const user = c.get("user");
  const uid = c.req.param("uid");
  const current = await requireProvider(uid, c.env);
  assertUniversityScope(c.get("user"), current.universityId ?? null);
  const parsed = patchSchema.safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid provider update", parsed.error.flatten());
  const body = parsed.data;

  const universityId = body.universityId ?? (current.universityId as string | null);
  if (!universityId) throw Errors.validation("Provider must have a university");
  assertUniversityScope(user, universityId);
  if (body.universityId) await validateUniversity(c.env, universityId);

  let keys = (current.serviceCategoryKeys ?? []) as string[];
  let ids = (current.serviceCategoryIds ?? []) as string[];
  if (body.serviceCategoryKeys) {
    const resolved = await validateServiceCategoryKeys(c.env, body.serviceCategoryKeys);
    keys = resolved.keys;
    ids = resolved.ids;
  }

  let status = body.status ?? (current.status as string);
  let approved = body.approved ?? current.approved === true;
  if (body.approve === true) {
    approved = true;
    if (status !== "suspended" && status !== "disabled") status = "active";
  }
  if (body.suspend === true) status = "suspended";
  if (body.enable === true) {
    status = "active";
    approved = true;
  }
  if (status === "disabled") approved = false;

  await setCustomClaims(c.env, uid, {
    role: "provider",
    universityId,
    serviceCategoryKeys: keys,
  });

  const now = new Date().toISOString();
  await patchDocument(c.env, `users/${encodeURIComponent(uid)}`, {
    role: "provider",
    universityId,
    serviceCategoryKeys: keys,
    serviceCategoryIds: ids,
    status,
    ...(body.displayName ? { displayName: body.displayName } : {}),
    ...(body.phone !== undefined ? { phone: body.phone } : {}),
    updatedBy: user.uid,
    updatedAt: now,
  });
  await patchDocument(c.env, `provider_profiles/${encodeURIComponent(uid)}`, {
    universityId,
    serviceCategoryKeys: keys,
    serviceCategoryIds: ids,
    status,
    approved,
    ...(body.displayName ? { displayName: body.displayName } : {}),
    ...(body.phone !== undefined ? { phone: body.phone } : {}),
    updatedBy: user.uid,
    updatedAt: now,
  });
  await auditMutation(c.env, user, "provider.update", "provider", uid, {
    status,
    approved: String(approved),
    fields: keys.join(","),
  });
  return c.json({ data: { uid, status, approved, universityId, serviceCategoryKeys: keys } });
});

adminProviderRoutes.post("/:uid/reset-password", async (c) => {
  const user = c.get("user");
  const uid = c.req.param("uid");
  const current = await requireProvider(uid, c.env);
  assertUniversityScope(user, current.universityId ?? null);
  // The dashboard calls this with no body: the Worker mints the one-time
  // credential and returns it exactly once. A supplied password is still
  // accepted for older admin tooling.
  const parsed = z
    .object({ temporaryPassword: z.string().min(8).max(128).optional() })
    .safeParse(await c.req.json().catch(() => ({})));
  if (!parsed.success) throw Errors.validation("Invalid temporary password", parsed.error.flatten());
  const temporaryPassword = parsed.data.temporaryPassword ?? generateTemporaryPassword();
  await resetAuthPassword(c.env, uid, temporaryPassword);
  await auditMutation(c.env, user, "provider.password.reset", "provider", uid);
  // Password is never persisted in Firestore or audit details.
  return c.json({ data: { uid, passwordReset: true, temporaryPassword } });
});

function generateTemporaryPassword(): string {
  // 32 hex chars from a Worker CSPRNG plus required character classes.
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  const hex = Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
  return `Qa1!${hex}Zz?`;
}

adminProviderRoutes.delete("/:uid", async (c) => {
  const user = c.get("user");
  const uid = c.req.param("uid");
  const current = await requireProvider(uid, c.env);
  assertUniversityScope(c.get("user"), current.universityId ?? null);
  await disableAuthUser(c.env, uid);
  const now = new Date().toISOString();
  await patchDocument(c.env, `users/${encodeURIComponent(uid)}`, {
    status: "disabled",
    updatedBy: user.uid,
    updatedAt: now,
  });
  await patchDocument(c.env, `provider_profiles/${encodeURIComponent(uid)}`, {
    status: "disabled",
    approved: false,
    updatedBy: user.uid,
    updatedAt: now,
  });
  await auditMutation(c.env, user, "provider.disable", "provider", uid);
  return c.json({ data: { uid, status: "disabled" } });
});

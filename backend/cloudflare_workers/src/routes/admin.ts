// src/routes/admin.ts
import { Hono } from "hono";
import type { Context } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import { requireRole, requirePermission } from "../middleware/auth";
import { completeDeletionJob, privilegedFetch, writeAudit } from "../services/firestore";

export const adminRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

// Role guard: all admin routes require at least a privileged role
adminRoutes.use("*", async (c, next) => {
  const user = c.get("user");
  const privileged = ["super_admin", "platform_admin", "university_admin", "operations_manager", "finance_manager", "content_moderator", "customer_support_agent"];
  if (!privileged.includes(user.role)) throw Errors.forbidden();
  await next();
});

const FS = (env: Env) => `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;

type AdminContext = Context<{ Bindings: Env; Variables: Variables }>;

const ADMIN_ROLES = ["super_admin", "platform_admin", "university_admin", "operations_manager", "finance_manager", "content_moderator", "customer_support_agent"];
const SUPER_ROLES = ["super_admin"];
const PLATFORM_ROLES = ["super_admin", "platform_admin"];
const PRICING_ROLES = ["super_admin", "platform_admin", "finance_manager"];
const ANALYTICS_COLLECTIONS = [
  "users", "universities", "food_orders", "transport_bookings",
  "accommodation_requests", "medical_appointments", "job_applications",
  "community_posts", "uniqsnap", "support_tickets",
];

/** Collections exposed through the generic audited admin document API. */
const COLLECTION_ACCESS: Record<string, { fields: string[]; roles: string[] }> = {
  universities: { fields: ["name", "slug", "description", "status", "emailDomains", "logoUrl", "bannerUrl"], roles: PLATFORM_ROLES },
  campuses: { fields: ["name", "code", "universityId", "status"], roles: ADMIN_ROLES },
  faculties: { fields: ["name", "code", "universityId", "status"], roles: ADMIN_ROLES },
  departments: { fields: ["name", "code", "facultyId", "universityId", "status"], roles: ADMIN_ROLES },
  coupons: { fields: ["code", "type", "valueMinor", "minOrderMinor", "maxUses", "expiresAt", "universityId", "active"], roles: ADMIN_ROLES },
  promotions: { fields: ["title", "description", "couponCode", "startsAt", "endsAt", "universityId", "active"], roles: ADMIN_ROLES },
  service_categories: { fields: ["key", "name", "description", "icon", "order", "status"], roles: PLATFORM_ROLES },
  food_orders: { fields: ["status"], roles: ADMIN_ROLES },
  community_reports: { fields: ["status", "reviewedAt", "assignedTo", "notes"], roles: ADMIN_ROLES },
  system_settings: { fields: ["platformFeePercent", "commissionPercent", "currency"], roles: SUPER_ROLES },
  uniqsnap: { fields: [], roles: ADMIN_ROLES },
  deletion_jobs: { fields: [], roles: ADMIN_ROLES },
};

function assertCollectionAccess(c: AdminContext, collection: string, write = false): { fields: string[]; roles: string[] } {
  const config = COLLECTION_ACCESS[collection];
  if (!config) throw Errors.notFound("Unknown collection");
  if (!config.roles.includes(c.get("user").role)) throw Errors.forbidden();
  if (write && config.fields.length === 0) throw Errors.forbidden("Collection is read-only");
  return config;
}

function toValue(value: unknown): any {
  if (value === null || value === undefined) return { nullValue: null };
  if (typeof value === "string") return { stringValue: value };
  if (typeof value === "boolean") return { booleanValue: value };
  if (typeof value === "number") return Number.isInteger(value) ? { integerValue: String(value) } : { doubleValue: value };
  if (Array.isArray(value)) return { arrayValue: { values: value.map(toValue) } };
  if (typeof value === "object") return { mapValue: { fields: Object.fromEntries(Object.entries(value as Record<string, unknown>).map(([k, v]) => [k, toValue(v)])) } };
  return { stringValue: String(value) };
}

function fromValue(value: any): unknown {
  if (!value || typeof value !== "object") return null;
  if ("stringValue" in value) return value.stringValue;
  if ("integerValue" in value) return Number(value.integerValue);
  if ("doubleValue" in value) return Number(value.doubleValue);
  if ("booleanValue" in value) return value.booleanValue;
  if ("timestampValue" in value) return value.timestampValue;
  if ("nullValue" in value) return null;
  if ("arrayValue" in value) return ((value.arrayValue?.values ?? []) as any[]).map(fromValue);
  if ("mapValue" in value) return Object.fromEntries(Object.entries(value.mapValue?.fields ?? {}).map(([k, v]) => [k, fromValue(v)]));
  return null;
}

function parseDoc(doc: any): Record<string, unknown> {
  const out: Record<string, unknown> = { id: doc.name?.split("/").pop() };
  for (const [key, value] of Object.entries(doc.fields ?? {})) out[key] = fromValue(value);
  return out;
}

async function countDocuments(env: Env, collection: string): Promise<number> {
  try {
    const res = await privilegedFetch(env, ":runAggregateQuery", {
      method: "POST",
      body: JSON.stringify({
        structuredAggregateQuery: {
          structuredQuery: { from: [{ collectionId: collection }] },
          aggregation: { count: {} },
        },
      }),
    });
    if (res.ok) {
      const rows = (await res.json()) as any[];
      const count = rows?.[0]?.result?.aggregate?.count;
      if (count !== undefined) return Number(count);
    }
  } catch (e) {
    console.error("aggregate count failed", collection, e);
  }
  const res = await privilegedFetch(env, `${collection}?pageSize=1000`);
  if (!res.ok) return 0;
  return ((await res.json()) as { documents?: unknown[] }).documents?.length ?? 0;
}

/** Record an admin mutation. Audit writes are best-effort and never fail the request. */
function audit(
  c: AdminContext,
  action: string,
  targetType: string,
  targetId: string,
  details?: Record<string, string>,
): Promise<void> {
  const user = c.get("user");
  return writeAudit(c.env, {
    actorId: user.uid,
    action,
    targetType,
    targetId,
    ...(user.universityId ? { universityId: user.universityId } : {}),
    ...(details ? { details } : {}),
  });
}

// --- Universities CRUD ---
const universitySchema = z.object({
  name: z.string().min(2).max(120),
  slug: z.string().min(2).max(80).optional(),
  description: z.string().max(500).optional(),
  status: z.enum(["active", "inactive"]).default("active"),
  emailDomains: z.array(z.string().min(3)).max(50).default([]),
  logoUrl: z.string().optional(),
  bannerUrl: z.string().optional(),
});

function slugify(value: string): string {
  return value
    .toLowerCase()
    .trim()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-|-$/g, "");
}

adminRoutes.get("/universities", async (c) => {
  assertCollectionAccess(c, "universities");
  const res = await privilegedFetch(c.env, "universities?pageSize=500");
  if (!res.ok) throw Errors.internal("Failed to fetch universities");
  const d = (await res.json()) as { documents?: any[] };
  const data = (d.documents ?? []).map(parseDoc);
  return c.json({
    data: c.req.query("includeInactive") === "true" ? data : data.filter((u: any) => u.status !== "inactive"),
  });
});

adminRoutes.post("/universities", async (c) => {
  const user = c.get("user");
  assertCollectionAccess(c, "universities", true);
  const parsed = universitySchema.safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid university", parsed.error.flatten());
  const body = parsed.data;
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const fields: Record<string, unknown> = {
    id: { stringValue: id },
    name: { stringValue: body.name },
    slug: { stringValue: body.slug || slugify(body.name) },
    status: { stringValue: body.status },
    emailDomains: { arrayValue: { values: body.emailDomains.map((x) => ({ stringValue: x })) } },
    createdAt: { timestampValue: now },
    updatedAt: { timestampValue: now },
    createdBy: { stringValue: user.uid },
  };
  if (body.description) fields.description = { stringValue: body.description };
  if (body.logoUrl) fields.logoUrl = { stringValue: body.logoUrl };
  if (body.bannerUrl) fields.bannerUrl = { stringValue: body.bannerUrl };
  const res = await privilegedFetch(c.env, `universities?documentId=${id}`, {
    method: "POST",
    body: JSON.stringify({ fields }),
  });
  if (!res.ok) throw Errors.internal("Failed to create university");
  await audit(c, "university.create", "university", id, { name: body.name });
  return c.json({ data: { id } }, 201);
});

adminRoutes.patch("/universities/:id", async (c) => {
  assertCollectionAccess(c, "universities", true);
  const id = c.req.param("id");
  const parsed = universitySchema.partial().safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid university", parsed.error.flatten());
  const body = parsed.data;
  const now = new Date().toISOString();
  const fields: Record<string, unknown> = {
    updatedAt: { timestampValue: now },
    updatedBy: { stringValue: c.get("user").uid },
  };
  const mask = ["updatedAt", "updatedBy"];
  for (const key of Object.keys(body) as (keyof typeof body)[]) {
    const value = body[key];
    if (value === undefined) continue;
    if (key === "emailDomains") {
      fields[key] = { arrayValue: { values: (value as string[]).map((x) => ({ stringValue: x })) } };
    } else {
      fields[key] = { stringValue: value as string };
    }
    mask.push(key);
  }
  const query = mask.map((m) => `updateMask.fieldPaths=${m}`).join("&");
  const r = await privilegedFetch(c.env, `universities/${encodeURIComponent(id)}?${query}`, {
    method: "PATCH",
    body: JSON.stringify({ fields }),
  });
  if (!r.ok) throw Errors.internal("Failed to update university");
  await audit(c, "university.update", "university", id, { fields: mask.join(",") });
  return c.json({ data: { id } });
});

adminRoutes.delete("/universities/:id", async (c) => {
  assertCollectionAccess(c, "universities", true);
  const id = c.req.param("id");
  const r = await privilegedFetch(c.env, `universities/${encodeURIComponent(id)}`, {
    method: "DELETE",
  });
  if (!r.ok) throw Errors.internal("Failed to delete university");
  await audit(c, "university.delete", "university", id);
  return c.json({ data: { id } });
});

// --- Users management ---
adminRoutes.get("/users", async (c) => {
  const universityId = c.req.query("universityId");
  const role = c.req.query("role");
  const res = await fetch(`${FS(c.env)}/users?pageSize=200`);
  const d = (await res.json()) as { documents?: any[] };
  let docs = d.documents ?? [];
  if (universityId) docs = docs.filter((x: any) => x.fields?.universityId?.stringValue === universityId);
  if (role) docs = docs.filter((x: any) => x.fields?.role?.stringValue === role);
  return c.json({ data: docs });
});

adminRoutes.patch("/users/:id", async (c) => {
  const user = c.get("user");
  if (!["super_admin", "platform_admin", "university_admin"].includes(user.role)) throw Errors.forbidden();
  const id = c.req.param("id");
  const body = await c.req.json();
  const now = new Date().toISOString();
  const fields: any = { updatedAt: { timestampValue: now }, updatedBy: { stringValue: user.uid } };
  const mask = ["updatedAt", "updatedBy"];
  for (const k of ["role", "status", "universityId", "campusId"]) {
    if (body[k] !== undefined) {
      fields[k] = { stringValue: body[k] };
      mask.push(k);
    }
  }
  // Prevent privileged role assignment by non-super admins
  if (body.role && ["super_admin", "platform_admin"].includes(body.role) && user.role !== "super_admin") {
    throw Errors.forbidden("Cannot assign privileged role");
  }
  const url = `${FS(c.env)}/users/${id}?updateMask.fieldPaths=${mask.join("&updateMask.fieldPaths=")}`;
  const r = await fetch(url, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields }),
  });
  if (!r.ok) throw Errors.internal("Failed to update user");
  await audit(c, "user.update", "user", id, { fields: Object.keys(body).join(",") });
  return c.json({ data: { id } });
});

// --- Config management ---
adminRoutes.get("/config/:key", async (c) => {
  const key = c.req.param("key");
  const res = await fetch(`${FS(c.env)}/${key}/global`.replace("//", "/"));
  // generic: try app_config
  const r = await fetch(`${FS(c.env)}/app_config/global`);
  if (!r.ok) return c.json({ data: null });
  return c.json({ data: await r.json() });
});

adminRoutes.put("/config/:key", async (c) => {
  const user = c.get("user");
  if (user.role !== "super_admin" && user.role !== "platform_admin") throw Errors.forbidden();
  const key = c.req.param("key");
  const body = await c.req.json();
  const now = new Date().toISOString();
  const collection = key === "app" ? "app_config" : key === "login" ? "login_config" : key === "dashboard" ? "dashboard_config" : "app_config";
  const docId = body.universityId ?? "global";
  const url = `${FS(c.env)}/${collection}?documentId=${docId}`;
  const res = await fetch(url, {
    method: "POST",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { ...body.fields, updatedAt: { timestampValue: now }, updatedBy: { stringValue: user.uid } } }),
  });
  // If exists, patch instead
  if (!res.ok) {
    const patchUrl = `${FS(c.env)}/${collection}/${docId}?updateMask.fieldPaths=updatedAt`;
    await fetch(patchUrl, { method: "PATCH", headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" }, body: JSON.stringify({ fields: { updatedAt: { timestampValue: now } } }) });
  }
  await audit(c, "config.update", "app_config", docId, { key });
  return c.json({ data: { key, docId } });
});

// --- Service management ---
adminRoutes.get("/services", async (c) => {
  const res = await fetch(`${FS(c.env)}/service_categories?pageSize=200`);
  const d = (await res.json()) as { documents?: unknown[] };
  return c.json({ data: d.documents ?? [] });
});

adminRoutes.post("/services", async (c) => {
  const user = c.get("user");
  if (user.role !== "super_admin" && user.role !== "platform_admin") throw Errors.forbidden();
  const body = await c.req.json();
  const id = body.id ?? crypto.randomUUID();
  const now = new Date().toISOString();
  const doc = {
    fields: {
      id: { stringValue: id },
      key: { stringValue: body.key },
      name: { stringValue: body.name },
      description: body.description ? { stringValue: body.description } : { nullValue: null },
      icon: body.icon ? { stringValue: body.icon } : { nullValue: null },
      order: { integerValue: String(body.order ?? 0) },
      status: { stringValue: body.status ?? "active" },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await fetch(`${FS(c.env)}/service_categories?documentId=${id}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to create service");
  await audit(c, "service.create", "service_category", id, { name: body.name });
  return c.json({ data: { id } }, 201);
});

adminRoutes.patch("/services/:id", async (c) => {
  if (!PLATFORM_ROLES.includes(c.get("user").role)) throw Errors.forbidden();
  const parsed = z.object({
    key: z.string().min(1).optional(),
    name: z.string().min(1).optional(),
    description: z.string().optional(),
    icon: z.string().optional(),
    order: z.number().int().optional(),
    status: z.enum(["active", "inactive"]).optional(),
  }).safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid service", parsed.error.flatten());
  const id = c.req.param("id");
  const fields: Record<string, unknown> = {
    updatedAt: { timestampValue: new Date().toISOString() },
    updatedBy: { stringValue: c.get("user").uid },
  };
  const mask = ["updatedAt", "updatedBy"];
  for (const [key, value] of Object.entries(parsed.data)) {
    if (value === undefined) continue;
    fields[key] = typeof value === "number"
      ? { integerValue: String(value) }
      : { stringValue: value as string };
    mask.push(key);
  }
  const query = mask.map((m) => `updateMask.fieldPaths=${m}`).join("&");
  const res = await privilegedFetch(c.env, `service_categories/${encodeURIComponent(id)}?${query}`, {
    method: "PATCH",
    body: JSON.stringify({ fields }),
  });
  if (!res.ok) throw Errors.internal("Failed to update service");
  await audit(c, "service.update", "service_category", id, { fields: mask.join(",") });
  return c.json({ data: { id } });
});

adminRoutes.delete("/services/:id", async (c) => {
  if (!PLATFORM_ROLES.includes(c.get("user").role)) throw Errors.forbidden();
  const id = c.req.param("id");
  const res = await privilegedFetch(c.env, `service_categories/${encodeURIComponent(id)}`, {
    method: "DELETE",
  });
  if (!res.ok) throw Errors.internal("Failed to delete service");
  await audit(c, "service.delete", "service_category", id);
  return c.json({ data: { id } });
});

// --- Food admin ---
adminRoutes.get("/food/orders", async (c) => {
  const status = c.req.query("status");
  const universityId = c.req.query("universityId");
  const body: any = {
    structuredQuery: {
      from: [{ collectionId: "food_orders" }],
      orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
      limit: 100,
    },
  };
  const res = await fetch(`${FS(c.env)}/:runQuery`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  if (!res.ok) return c.json({ data: [] });
  const rows = (await res.json()) as { document?: any }[];
  let docs = rows.map((r) => r.document).filter(Boolean) as any[];
  if (status) docs = docs.filter((d) => d.fields?.status?.stringValue === status);
  if (universityId) docs = docs.filter((d) => d.fields?.universityId?.stringValue === universityId);
  return c.json({ data: docs });
});

adminRoutes.post("/food/vendors/:id/approve", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const now = new Date().toISOString();
  await fetch(`${FS(c.env)}/vendors/${id}?updateMask.fieldPaths=status&updateMask.fieldPaths=updatedAt`, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { status: { stringValue: "active" }, updatedAt: { timestampValue: now } } }),
  });
  await audit(c, "food.vendor.approve", "vendor", id);
  return c.json({ data: { id, status: "active" } });
});

// --- Accommodation admin ---
adminRoutes.post("/accommodation/listings/:id/approve", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const now = new Date().toISOString();
  await fetch(`${FS(c.env)}/accommodation_listings/${id}?updateMask.fieldPaths=status&updateMask.fieldPaths=updatedAt`, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { status: { stringValue: "approved" }, updatedAt: { timestampValue: now } } }),
  });
  await audit(c, "accommodation.listing.approve", "accommodation_listing", id);
  return c.json({ data: { id, status: "approved" } });
});

adminRoutes.post("/accommodation/listings/:id/reject", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const now = new Date().toISOString();
  await fetch(`${FS(c.env)}/accommodation_listings/${id}?updateMask.fieldPaths=status&updateMask.fieldPaths=updatedAt`, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { status: { stringValue: "rejected" }, updatedAt: { timestampValue: now } } }),
  });
  await audit(c, "accommodation.listing.reject", "accommodation_listing", id);
  return c.json({ data: { id, status: "rejected" } });
});

// --- Healthcare admin ---
adminRoutes.post("/healthcare/providers/:id/verify", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const now = new Date().toISOString();
  await fetch(`${FS(c.env)}/healthcare_providers/${id}?updateMask.fieldPaths=status&updateMask.fieldPaths=updatedAt`, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { status: { stringValue: "verified" }, updatedAt: { timestampValue: now } } }),
  });
  await audit(c, "healthcare.provider.verify", "healthcare_provider", id);
  return c.json({ data: { id, status: "verified" } });
});

// --- Jobs admin ---
adminRoutes.post("/jobs/:id/approve", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const now = new Date().toISOString();
  await fetch(`${FS(c.env)}/job_listings/${id}?updateMask.fieldPaths=status&updateMask.fieldPaths=updatedAt`, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { status: { stringValue: "approved" }, updatedAt: { timestampValue: now } } }),
  });
  await audit(c, "job.approve", "job_listing", id);
  return c.json({ data: { id, status: "approved" } });
});

adminRoutes.post("/jobs/:id/reject", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const now = new Date().toISOString();
  await fetch(`${FS(c.env)}/job_listings/${id}?updateMask.fieldPaths=status&updateMask.fieldPaths=updatedAt`, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { status: { stringValue: "rejected" }, updatedAt: { timestampValue: now } } }),
  });
  await audit(c, "job.reject", "job_listing", id);
  return c.json({ data: { id, status: "rejected" } });
});

// --- Community moderation ---
adminRoutes.get("/community/reports", async (c) => {
  const res = await fetch(`${FS(c.env)}/community_reports?pageSize=200`);
  const d = (await res.json()) as { documents?: unknown[] };
  return c.json({ data: d.documents ?? [] });
});

adminRoutes.post("/community/posts/:id/remove", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const now = new Date().toISOString();
  await fetch(`${FS(c.env)}/community_posts/${id}?updateMask.fieldPaths=status&updateMask.fieldPaths=updatedAt`, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { status: { stringValue: "removed" }, updatedAt: { timestampValue: now } } }),
  });
  await audit(c, "community.post.remove", "community_post", id);
  return c.json({ data: { id, status: "removed" } });
});

adminRoutes.post("/community/users/:id/suspend", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const now = new Date().toISOString();
  await fetch(`${FS(c.env)}/users/${id}?updateMask.fieldPaths=status&updateMask.fieldPaths=updatedAt`, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { status: { stringValue: "suspended" }, updatedAt: { timestampValue: now } } }),
  });
  await audit(c, "community.user.suspend", "user", id);
  return c.json({ data: { id, status: "suspended" } });
});

// --- UniqSnap admin ---
adminRoutes.get("/uniqsnap/usage", async (c) => {
  const res = await privilegedFetch(c.env, "uniqsnap?pageSize=500");
  const d = (await res.json()) as { documents?: any[] };
  const docs = d.documents ?? [];
  const byStatus: Record<string, number> = {};
  for (const x of docs) {
    const s = (x as any).fields?.status?.stringValue ?? "unknown";
    byStatus[s] = (byStatus[s] ?? 0) + 1;
  }
  return c.json({ data: { total: docs.length, byStatus } });
});

adminRoutes.post("/uniqsnap/:id/retry-deletion", async (c) => {
  const id = c.req.param("id");
  const res = await privilegedFetch(c.env, `uniqsnap/${id}`);
  if (!res.ok) throw Errors.notFound("Snap not found");
  const doc = (await res.json()) as any;
  const key = doc.fields?.r2Key?.stringValue as string | undefined;
  const thumb = doc.fields?.thumbnailKey?.stringValue as string | undefined;

  if (key) {
    const { deleteObject } = await import("../security/r2");
    try {
      await deleteObject(c.env, "ephemeral", key);
      if (thumb) await deleteObject(c.env, "ephemeral", thumb);
    } catch (e) {
      await audit(c, "uniqsnap.deletion.retry_failed", "uniqsnap", id, {
        error: `${e}`,
      });
      throw Errors.internal("Deletion retry failed");
    }
  }

  const now = new Date().toISOString();
  await privilegedFetch(
    c.env,
    `uniqsnap/${id}?updateMask.fieldPaths=deletionStatus&updateMask.fieldPaths=updatedAt`,
    {
      method: "PATCH",
      body: JSON.stringify({
        fields: {
          deletionStatus: { stringValue: "deleted" },
          updatedAt: { timestampValue: now },
        },
      }),
    },
  );

  // Close any retry jobs that were tracking this snap.
  const jobsRes = await privilegedFetch(c.env, "deletion_jobs?pageSize=300");
  if (jobsRes.ok) {
    const jobs = ((await jobsRes.json()) as { documents?: any[] }).documents ?? [];
    for (const job of jobs) {
      const f = job.fields;
      const status = f?.status?.stringValue;
      if (f?.targetId?.stringValue !== id) continue;
      if (status !== "pending" && status !== "failed") continue;
      const jobId = f?.id?.stringValue;
      if (jobId) {
        const attempts = parseInt(f?.attempts?.integerValue ?? "0", 10);
        await completeDeletionJob(c.env, jobId, attempts + 1, false);
      }
    }
  }

  await audit(c, "uniqsnap.deletion.retry", "uniqsnap", id, {
    result: "deleted",
  });
  return c.json({ data: { id, deletionStatus: "deleted" } });
});

// --- Generic audited collection API for admin dashboards ---
adminRoutes.get("/documents/:collection", async (c) => {
  assertCollectionAccess(c, c.req.param("collection"));
  const collection = c.req.param("collection");
  const limit = Math.min(parseInt(c.req.query("limit") ?? "200", 10) || 200, 500);
  const res = await privilegedFetch(c.env, `${collection}?pageSize=${limit}`);
  if (!res.ok) throw Errors.internal(`Failed to fetch ${collection}`);
  const d = (await res.json()) as { documents?: any[] };
  let data = (d.documents ?? []).map(parseDoc);
  const status = c.req.query("status");
  const universityId = c.req.query("universityId");
  if (status) data = data.filter((doc: any) => doc.status === status);
  if (universityId) data = data.filter((doc: any) => doc.universityId === universityId);
  return c.json({ data });
});

adminRoutes.post("/documents/:collection", async (c) => {
  const collection = c.req.param("collection");
  const config = assertCollectionAccess(c, collection, true);
  const body = await c.req.json();
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    throw Errors.validation("Request body must be an object");
  }
  const id = typeof body.id === "string" && body.id ? body.id : crypto.randomUUID();
  const now = new Date().toISOString();
  const fields: Record<string, unknown> = {
    id: { stringValue: id },
    createdAt: { timestampValue: now },
    updatedAt: { timestampValue: now },
    createdBy: { stringValue: c.get("user").uid },
  };
  for (const key of config.fields) {
    if (body[key] === undefined) continue;
    fields[key] = toValue(body[key]);
  }
  const res = await privilegedFetch(c.env, `${collection}?documentId=${encodeURIComponent(id)}`, {
    method: "POST",
    body: JSON.stringify({ fields }),
  });
  if (!res.ok) throw Errors.internal(`Failed to create ${collection} document`);
  await audit(c, `${collection}.create`, collection, id, { fields: Object.keys(body).join(",") });
  return c.json({ data: { id } }, 201);
});

adminRoutes.patch("/documents/:collection/:id", async (c) => {
  const collection = c.req.param("collection");
  const config = assertCollectionAccess(c, collection, true);
  const id = c.req.param("id");
  const body = await c.req.json();
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    throw Errors.validation("Request body must be an object");
  }
  const fields: Record<string, unknown> = {
    updatedAt: { timestampValue: new Date().toISOString() },
    updatedBy: { stringValue: c.get("user").uid },
  };
  const mask = ["updatedAt", "updatedBy"];
  for (const key of config.fields) {
    if (body[key] === undefined) continue;
    fields[key] = toValue(body[key]);
    mask.push(key);
  }
  const query = mask.map((m) => `updateMask.fieldPaths=${m}`).join("&");
  const res = await privilegedFetch(
    c.env,
    `${collection}/${encodeURIComponent(id)}?${query}`,
    { method: "PATCH", body: JSON.stringify({ fields }) },
  );
  if (!res.ok) throw Errors.internal(`Failed to update ${collection} document`);
  await audit(c, `${collection}.update`, collection, id, { fields: mask.join(",") });
  return c.json({ data: { id } });
});

adminRoutes.delete("/documents/:collection/:id", async (c) => {
  const collection = c.req.param("collection");
  assertCollectionAccess(c, collection, true);
  const id = c.req.param("id");
  const res = await privilegedFetch(c.env, `${collection}/${encodeURIComponent(id)}`, {
    method: "DELETE",
  });
  if (!res.ok) throw Errors.internal(`Failed to delete ${collection} document`);
  await audit(c, `${collection}.delete`, collection, id);
  return c.json({ data: { id } });
});

// --- Pricing rules ---
adminRoutes.get("/pricing", async (c) => {
  if (!PRICING_ROLES.includes(c.get("user").role)) throw Errors.forbidden();
  const res = await privilegedFetch(c.env, "system_settings/pricing");
  if (!res.ok) return c.json({ data: null });
  const doc = (await res.json()) as any;
  return c.json({ data: parseDoc(doc) });
});

adminRoutes.put("/pricing", async (c) => {
  if (!PRICING_ROLES.includes(c.get("user").role)) throw Errors.forbidden();
  const parsed = z.object({
    platformFeePercent: z.number().min(0).max(100),
    commissionPercent: z.number().min(0).max(100),
    currency: z.string().min(3).max(3),
  }).safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid pricing rules", parsed.error.flatten());
  const now = new Date().toISOString();
  const fields = {
    platformFeePercent: { doubleValue: parsed.data.platformFeePercent },
    commissionPercent: { doubleValue: parsed.data.commissionPercent },
    currency: { stringValue: parsed.data.currency },
    updatedAt: { timestampValue: now },
    updatedBy: { stringValue: c.get("user").uid },
  };
  const mask = Object.keys(fields).map((m) => `updateMask.fieldPaths=${m}`).join("&");
  const res = await privilegedFetch(c.env, `system_settings/pricing?${mask}`, {
    method: "PATCH",
    body: JSON.stringify({ fields }),
  });
  if (!res.ok) throw Errors.internal("Failed to save pricing rules");
  await audit(c, "pricing.update", "system_settings", "pricing", {
    fields: Object.keys(parsed.data).join(","),
  });
  return c.json({ data: parsed.data });
});

// --- Analytics summary & export ---
adminRoutes.get("/analytics/summary", async (c) => {
  if (!PRICING_ROLES.includes(c.get("user").role) && c.get("user").role !== "operations_manager") {
    throw Errors.forbidden();
  }
  const entries = await Promise.all(
    ANALYTICS_COLLECTIONS.map(async (collection) => [collection, await countDocuments(c.env, collection)] as const),
  );
  return c.json({ data: Object.fromEntries(entries) });
});

adminRoutes.get("/analytics/export/:collection", async (c) => {
  if (!PRICING_ROLES.includes(c.get("user").role) && c.get("user").role !== "operations_manager") {
    throw Errors.forbidden();
  }
  const collection = c.req.param("collection");
  if (!ANALYTICS_COLLECTIONS.includes(collection)) throw Errors.notFound("Unknown collection");
  const limit = Math.min(parseInt(c.req.query("limit") ?? "1000", 10) || 1000, 5000);
  const pageToken = c.req.query("pageToken");
  const params = new URLSearchParams({ pageSize: String(limit) });
  if (pageToken) params.set("pageToken", pageToken);
  const res = await privilegedFetch(c.env, `${collection}?${params.toString()}`);
  if (!res.ok) throw Errors.internal("Failed to export collection");
  const d = (await res.json()) as { documents?: any[]; nextPageToken?: string };
  await audit(c, "analytics.export", "analytics", collection, { rows: String(d.documents?.length ?? 0) });
  return c.json({
    data: (d.documents ?? []).map(parseDoc),
    nextCursor: d.nextPageToken ?? null,
  });
});

// --- Audit logs ---
adminRoutes.get("/audit-logs", async (c) => {
  if (!PLATFORM_ROLES.includes(c.get("user").role)) throw Errors.forbidden();
  const limit = Math.min(parseInt(c.req.query("limit") ?? "300", 10) || 300, 1000);
  const res = await privilegedFetch(c.env, `audit_logs?pageSize=${limit}`);
  if (!res.ok) throw Errors.internal("Failed to fetch audit logs");
  const d = (await res.json()) as { documents?: any[] };
  let data = (d.documents ?? []).map((doc) => ({
    ...parseDoc(doc),
    details: (() => {
      const raw = doc.fields?.details?.stringValue;
      if (!raw) return null;
      try { return JSON.parse(raw); } catch { return raw; }
    })(),
  }));
  const action = c.req.query("action");
  const actorId = c.req.query("actorId");
  const targetId = c.req.query("targetId");
  if (action) data = data.filter((x: any) => `${x.action ?? ''}`.toLowerCase().includes(action.toLowerCase()));
  if (actorId) data = data.filter((x: any) => x.actorId === actorId);
  if (targetId) data = data.filter((x: any) => x.targetId === targetId);
  return c.json({ data });
});

// --- Support admin ---
adminRoutes.patch("/support/tickets/:id", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const body = await c.req.json();
  const now = new Date().toISOString();
  const fields: any = { updatedAt: { timestampValue: now } };
  const mask = ["updatedAt"];
  if (body.status) { fields.status = { stringValue: body.status }; mask.push("status"); }
  if (body.assignedTo) { fields.assignedTo = { stringValue: body.assignedTo }; mask.push("assignedTo"); }
  if (body.priority) { fields.priority = { stringValue: body.priority }; mask.push("priority"); }
  const url = `${FS(c.env)}/support_tickets/${id}?updateMask.fieldPaths=${mask.join("&updateMask.fieldPaths=")}`;
  await fetch(url, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields }),
  });
  await audit(c, "support.ticket.update", "support_ticket", id, {
    fields: Object.keys(body).join(","),
  });
  return c.json({ data: { id } });
});

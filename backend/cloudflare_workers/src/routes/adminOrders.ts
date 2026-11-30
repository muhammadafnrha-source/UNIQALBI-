// Unified, tenant-scoped order queue for admins and orders staff.
// Registered before the generic admin router so /admin/orders is never
// swallowed by /admin/:collection style routes.
import { Hono } from "hono";
import { z } from "zod";
import type { AuthedUser, Env, Variables } from "../types";
import { Errors } from "../types";
import {
  ADMIN_ROLES,
  ORDERS_ADMIN_ROLES,
  assertUniversityScope,
  isPlatformRole,
  requireRole,
} from "../middleware/auth";
import {
  auditMutation,
  getDocument,
  patchDocument,
  queryDocuments,
  type DocFilter,
} from "../services/firestoreDocs";
import { VALID_TRANSITIONS } from "./food";

export const adminOrdersRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

// orders_admin is deliberately not in ADMIN_ROLES; it is added here explicitly.
adminOrdersRoutes.use("*", requireRole(...ADMIN_ROLES, ...ORDERS_ADMIN_ROLES));
adminOrdersRoutes.use("*", async (c, next) => {
  // Force a concrete university for every scoped role, even with no query.
  resolveUniversityScope(c.get("user"), c.req.query("universityId") ?? undefined);
  await next();
});

interface OrderCollectionConfig {
  serviceKey: string;
  transitions: Record<string, string[]>;
}

/** Supported order collections and their canonical service keys. */
export const ORDER_COLLECTIONS: Record<string, OrderCollectionConfig> = {
  food_orders: { serviceKey: "food", transitions: VALID_TRANSITIONS },
  transport_bookings: {
    serviceKey: "transport",
    transitions: {
      pending: ["confirmed", "cancelled"],
      confirmed: ["completed", "cancelled"],
    },
  },
  accommodation_requests: {
    serviceKey: "accommodation",
    transitions: {
      pending: ["approved", "rejected", "cancelled"],
      approved: ["completed", "cancelled"],
    },
  },
  medical_appointments: {
    serviceKey: "healthcare",
    transitions: {
      requested: ["confirmed", "rejected", "cancelled"],
      confirmed: ["completed", "cancelled"],
    },
  },
  job_applications: {
    serviceKey: "jobs",
    transitions: {
      applied: ["reviewing", "rejected"],
      reviewing: ["shortlisted", "rejected"],
      shortlisted: ["hired", "rejected"],
    },
  },
};

export function orderServiceKey(collection: string, doc: Record<string, any> = {}): string {
  const stored = typeof doc.serviceKey === "string" && doc.serviceKey ? doc.serviceKey : null;
  return stored ?? ORDER_COLLECTIONS[collection]?.serviceKey ?? collection;
}

/** Unified list item shape shared by admin and provider order endpoints. */
export function orderItemView(
  id: string,
  collection: string,
  doc: Record<string, any>,
) {
  const items = Array.isArray(doc.items)
    ? doc.items
    : Array.isArray(doc.seats)
      ? doc.seats
      : null;
  return {
    id,
    collection,
    serviceKey: orderServiceKey(collection, doc),
    universityId: String(doc.universityId ?? ""),
    ...(doc.categoryId ? { categoryId: String(doc.categoryId) } : {}),
    ...(doc.vendorId ? { vendorId: String(doc.vendorId) } : {}),
    ...(doc.providerId ? { providerId: String(doc.providerId) } : {}),
    ...(doc.studentId ? { studentId: String(doc.studentId) } : {}),
    status: String(doc.status ?? "pending"),
    totalMinor: Number(doc.totalMinor ?? doc.feeMinor ?? doc.priceMinor ?? 0),
    currency: String(doc.currency ?? "LKR"),
    itemCount: items === null ? 1 : items.length,
    createdAt: doc.createdAt ?? null,
    ...(doc.archivedAt ? { archivedAt: doc.archivedAt } : {}),
  };
}

/** Platform roles may omit universityId (= all); every other role is forced. */
export function resolveUniversityScope(
  user: AuthedUser,
  requestedUniversityId?: string | null,
): string | null {
  assertUniversityScope(user, requestedUniversityId ?? undefined);
  if (isPlatformRole(user.role)) return requestedUniversityId ?? null;
  if (!user.universityId) throw Errors.forbidden("No university scope");
  return user.universityId;
}

function assertLoadedDocScope(user: AuthedUser, doc: Record<string, any>): void {
  if (isPlatformRole(user.role)) return;
  assertUniversityScope(user, doc.universityId ?? null);
  if (!doc.universityId || doc.universityId !== user.universityId) {
    throw Errors.forbidden("Cross-university access denied");
  }
}

function assertCollection(collection: string): OrderCollectionConfig {
  const config = ORDER_COLLECTIONS[collection];
  if (!config) throw Errors.validation("Unsupported order collection");
  return config;
}

const statusSchema = z.object({ status: z.string().min(1).max(64) });

adminOrdersRoutes.get("/", async (c) => {
  const scope = resolveUniversityScope(c.get("user"), c.req.query("universityId") ?? undefined);
  const status = c.req.query("status");
  const serviceKey = c.req.query("serviceKey");
  const categoryId = c.req.query("categoryId");
  const includeArchived = c.req.query("includeArchived") === "true";
  const limitRaw = parseInt(c.req.query("limit") ?? "100", 10);
  const limit = Math.min(Number.isFinite(limitRaw) && limitRaw > 0 ? limitRaw : 100, 500);

  const lists = await Promise.all(
    Object.keys(ORDER_COLLECTIONS).map(async (collection) => {
      const filters: DocFilter[] = [];
      // Server-side tenant filter (never post-fetch-only).
      if (scope) filters.push({ field: "universityId", value: scope });
      if (status) filters.push({ field: "status", value: status });
      if (categoryId) filters.push({ field: "categoryId", value: categoryId });
      const docs = await queryDocuments(c.env, collection, filters, { limit });
      return docs
        .filter((doc) => !serviceKey || orderServiceKey(collection, doc) === serviceKey)
        .filter((doc) => includeArchived || (!doc.archivedAt && doc.hiddenForAdmin !== true))
        .map((doc) => orderItemView(String(doc.id ?? ""), collection, doc));
    }),
  );

  const data = lists
    .flat()
    .sort((a, b) => String(b.createdAt ?? "").localeCompare(String(a.createdAt ?? "")))
    .slice(0, limit);
  return c.json({ data, meta: { universityId: scope } });
});

adminOrdersRoutes.patch("/:collection/:id/status", async (c) => {
  const user = c.get("user");
  const collection = c.req.param("collection");
  const config = assertCollection(collection);
  const id = c.req.param("id");
  const parsed = statusSchema.safeParse(await c.req.json().catch(() => null));
  if (!parsed.success) throw Errors.validation("status is required", parsed.error.flatten());
  const status = parsed.data.status;

  const doc = await getDocument(c.env, `${collection}/${encodeURIComponent(id)}`);
  if (!doc) throw Errors.notFound("Order not found");
  assertLoadedDocScope(user, doc);
  const current = String(doc.status ?? "");
  if (!config.transitions[current]?.includes(status)) {
    throw Errors.validation(`Invalid transition ${current} -> ${status}`);
  }

  const now = new Date().toISOString();
  const values = {
    status,
    updatedAt: now,
    updatedBy: user.uid,
    statusChangedAt: now,
    statusChangedBy: user.uid,
  };
  await patchDocument(c.env, `${collection}/${encodeURIComponent(id)}`, values);
  await auditMutation(c.env, user, "orders.status.update", collection, id, {
    from: current,
    to: status,
  });
  return c.json({ data: orderItemView(id, collection, { ...doc, ...values }) });
});

adminOrdersRoutes.post("/:collection/:id/archive", async (c) => {
  const user = c.get("user");
  const collection = c.req.param("collection");
  assertCollection(collection);
  const id = c.req.param("id");
  const doc = await getDocument(c.env, `${collection}/${encodeURIComponent(id)}`);
  if (!doc) throw Errors.notFound("Order not found");
  assertLoadedDocScope(user, doc);

  const archivedAt = new Date().toISOString();
  await patchDocument(c.env, `${collection}/${encodeURIComponent(id)}`, {
    archivedAt,
    archivedBy: user.uid,
    hiddenForAdmin: true,
    updatedAt: archivedAt,
    updatedBy: user.uid,
  });
  await auditMutation(c.env, user, "orders.archive", collection, id);
  return c.json({ data: { id, archivedAt } });
});

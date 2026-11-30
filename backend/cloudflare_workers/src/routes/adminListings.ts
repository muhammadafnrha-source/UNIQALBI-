// Unified listing review. service_listings is the v2 collection; the legacy
// `listings` (and service-specific) collections are also readable/editable.
//
// Admin Dashboard contract:
//   GET    /admin/listings?universityId&approvalStatus&serviceKey&search
//   PATCH  /admin/listings  { id, ...plainFields }   (id in JSON body)
//   POST   /admin/listings  { id, action, ...plainFields }
//   DELETE /admin/listings/:id
// Path-id variants are kept for compatibility.
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import {
  ADMIN_ROLES,
  assertUniversityScope,
  requireAdminRoles,
} from "../middleware/auth";
import {
  auditMutation,
  createDocument,
  getDocument,
  listDocuments,
  patchDocument,
} from "../services/firestoreDocs";
import { MAX_PRICE_MINOR, resolvePricing } from "./providerListings";

/** Shared pricing/detail fields; pricing is always derived server-side. */
const detailFields = {
  ingredients: z.array(z.unknown()).max(100).optional(),
  allergens: z.array(z.unknown()).max(100).optional(),
  variations: z.array(z.unknown()).max(100).optional(),
  addons: z.array(z.unknown()).max(100).optional(),
  stock: z.number().int().min(0).optional(),
  prepTimeMinutes: z.number().int().min(0).max(1440).optional(),
  mealSchedule: z.union([z.array(z.unknown()).max(30), z.record(z.unknown())]).optional(),
};

const offerField = z.number().int().min(1).max(MAX_PRICE_MINOR).nullable().optional();

export const adminListingRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
adminListingRoutes.use("*", requireAdminRoles(...ADMIN_ROLES));

const COLLECTIONS = new Set([
  "service_listings",
  "listings",
  "accommodation_listings",
  "job_listings",
  "food_listings",
]);
const WRITE_ROLES = new Set([
  "super_admin",
  "platform_admin",
  "university_admin",
  "operations_manager",
  "content_moderator",
]);

function collectionFrom(c: any): string {
  const raw = c.req.query("collection") ?? "service_listings";
  if (!COLLECTIONS.has(raw)) throw Errors.validation("Unsupported listing collection");
  return raw;
}

function assertWrite(c: any) {
  if (!WRITE_ROLES.has(c.get("user").role)) throw Errors.forbidden();
}

const editSchema = z.object({
  title: z.string().min(1).max(160).optional(),
  description: z.string().max(5000).optional(),
  imageUrl: z.string().max(1000).optional(),
  categoryId: z.string().min(1).max(128).optional(),
  // Legacy clients may still send priceMinor; it is ignored when pricing is present.
  priceMinor: z.number().int().min(0).max(MAX_PRICE_MINOR).optional(),
  originalPriceMinor: z.number().int().min(1).max(MAX_PRICE_MINOR).optional(),
  offerPriceMinor: offerField,
  ...detailFields,
  currency: z.string().length(3).toUpperCase().optional(),
  available: z.boolean().optional(),
  serviceKey: z.string().min(1).max(64).optional(),
  approvalStatus: z.enum(["pending", "approved", "rejected", "disabled", "removed"]).optional(),
  status: z.string().max(40).optional(),
  action: z.enum(["approve", "reject", "disable", "remove"]).optional(),
  reason: z.string().max(500).optional(),
  notes: z.string().max(1000).optional(),
});

const idSchema = z.object({ id: z.string().min(1).max(128) });

const createSchema = z.object({
  universityId: z.string().min(1).max(128).optional(),
  serviceKey: z.string().min(1).max(64),
  categoryId: z.string().max(128).optional(),
  title: z.string().min(1).max(160),
  description: z.string().max(5000).optional(),
  imageUrl: z.string().max(1000).optional(),
  priceMinor: z.number().int().min(0).max(MAX_PRICE_MINOR).optional(),
  originalPriceMinor: z.number().int().min(1).max(MAX_PRICE_MINOR).optional(),
  offerPriceMinor: offerField,
  ...detailFields,
  currency: z.string().length(3).toUpperCase().optional(),
  available: z.boolean().optional(),
  providerId: z.string().max(128).optional(),
  vendorId: z.string().max(128).optional(),
});

const ACTIONS: Record<string, { approvalStatus: string; status: string; available: boolean }> = {
  approve: { approvalStatus: "approved", status: "active", available: true },
  reject: { approvalStatus: "rejected", status: "rejected", available: false },
  disable: { approvalStatus: "disabled", status: "disabled", available: false },
  remove: { approvalStatus: "removed", status: "removed", available: false },
};

function moderationFromApproval(approvalStatus: string) {
  return {
    status: approvalStatus === "approved" ? "active" : approvalStatus,
    available: approvalStatus === "approved",
  };
}

function scopeCheck(c: any, doc: Record<string, any>) {
  assertUniversityScope(c.get("user"), (doc.universityId as string | undefined) ?? null);
}

adminListingRoutes.get("/", async (c) => {
  const collection = collectionFrom(c);
  const user = c.get("user");
  const universityId = c.req.query("universityId");
  assertUniversityScope(user, universityId ?? undefined);
  const docs = await listDocuments(c.env, `${collection}?pageSize=1000`);
  const filters: Record<string, string | undefined> = {
    serviceKey: c.req.query("serviceKey"),
    approvalStatus: c.req.query("approvalStatus"),
    status: c.req.query("status"),
    providerId: c.req.query("providerId"),
    categoryId: c.req.query("categoryId"),
    universityId,
  };
  const q = (c.req.query("q") ?? c.req.query("search") ?? "").toLowerCase();
  const data = docs
    .filter((d) => Object.entries(filters).every(([key, value]) => !value || String(d[key] ?? "") === value))
    .filter((d) => !q || `${String(d.title ?? "")} ${String(d.description ?? "")}`.toLowerCase().includes(q))
    .filter((d) => !d.universityId || (user.role !== "super_admin" && user.role !== "platform_admin" ? d.universityId === user.universityId : true));
  return c.json({ data, collection });
});

adminListingRoutes.get("/:id", async (c) => {
  const collection = collectionFrom(c);
  const doc = await getDocument(c.env, `${collection}/${encodeURIComponent(c.req.param("id"))}`);
  if (!doc) throw Errors.notFound("Listing not found");
  scopeCheck(c, doc);
  return c.json({ data: doc, collection });
});

/** Shared body/path update. Plain JSON only; ownership and moderation fields
 * are set by the Worker, never trusted from the client. */
async function updateListing(c: any, id: string, raw: unknown) {
  assertWrite(c);
  const collection = collectionFrom(c);
  const doc = await getDocument(c.env, `${collection}/${encodeURIComponent(id)}`);
  if (!doc) throw Errors.notFound("Listing not found");
  scopeCheck(c, doc);
  const parsed = editSchema.safeParse(raw);
  if (!parsed.success) throw Errors.validation("Invalid listing update", parsed.error.flatten());
  const body = parsed.data;
  const user = c.get("user");

  const actionValues = body.action ? ACTIONS[body.action] : undefined;
  const approvalValues = body.approvalStatus ? moderationFromApproval(body.approvalStatus) : undefined;
  const hasContentEdit = Object.keys(body).some(
    (key) => key !== "action" && key !== "approvalStatus" && key !== "status" && key !== "reason" && key !== "notes",
  );

  const values: Record<string, unknown> = { ...body };
  delete values.action;
  delete values.reason;
  delete values.notes;
  if (body.originalPriceMinor !== undefined || body.offerPriceMinor !== undefined || body.priceMinor !== undefined) {
    const pricing = resolvePricing(
      {
        originalPriceMinor: body.originalPriceMinor ?? body.priceMinor,
        offerPriceMinor: body.offerPriceMinor,
      },
      doc,
    );
    delete values.priceMinor;
    Object.assign(values, pricing);
  }
  if (actionValues) {
    values.approvalStatus = body.approvalStatus ?? actionValues.approvalStatus;
    values.status = body.status ?? actionValues.status;
    values.available = actionValues.available;
  } else if (approvalValues) {
    values.status = body.status ?? approvalValues.status;
    values.available = approvalValues.available;
  } else {
    // Any content edit returns the listing to moderation.
    if (hasContentEdit) {
      values.approvalStatus = "pending";
      if (collection === "service_listings") values.status = "pending";
    }
  }
  values.updatedBy = user.uid;
  values.updatedAt = new Date().toISOString();
  if (body.reason) values.moderationReason = body.reason;
  if (body.notes) values.moderationNotes = body.notes;

  await patchDocument(c.env, `${collection}/${encodeURIComponent(id)}`, values);
  await auditMutation(c.env, user, `listing.${body.action ?? "update"}`, collection, id, {
    fields: Object.keys(body).join(","),
    ...(body.reason ? { reason: body.reason } : {}),
  });
  return c.json({ data: { id, collection, ...values } });
}

async function removeListing(c: any, id: string) {
  assertWrite(c);
  const collection = collectionFrom(c);
  const doc = await getDocument(c.env, `${collection}/${encodeURIComponent(id)}`);
  if (!doc) throw Errors.notFound("Listing not found");
  scopeCheck(c, doc);
  const user = c.get("user");
  const values = {
    approvalStatus: "removed",
    status: "removed",
    available: false,
    updatedBy: user.uid,
    updatedAt: new Date().toISOString(),
  };
  await patchDocument(c.env, `${collection}/${encodeURIComponent(id)}`, values);
  await auditMutation(c.env, user, "listing.remove", collection, id, {
    universityId: String(doc.universityId ?? ""),
  });
  return c.json({ data: { id, collection, ...values } });
}

// Dashboard shapes: id may travel in the JSON body or the query string.
adminListingRoutes.patch("/", async (c) => {
  const raw = await c.req.json().catch(() => null);
  const parsed = idSchema.safeParse(raw);
  if (!parsed.success) throw Errors.validation("A listing id is required");
  const { id: _id, ...patch } = raw as Record<string, unknown>;
  return updateListing(c, parsed.data.id, patch);
});

adminListingRoutes.post("/", async (c) => {
  const raw = await c.req.json().catch(() => null);
  const withId = idSchema.safeParse(raw);
  if (withId.success) {
    const { id: _id, ...patch } = raw as Record<string, unknown>;
    return updateListing(c, withId.data.id, patch);
  }
  assertWrite(c);
  const collection = collectionFrom(c);
  const parsed = createSchema.safeParse(raw);
  if (!parsed.success) throw Errors.validation("Invalid listing", parsed.error.flatten());
  const body = parsed.data;
  assertUniversityScope(c.get("user"), body.universityId ?? undefined);
  const pricing = resolvePricing({
    originalPriceMinor: body.originalPriceMinor ?? body.priceMinor,
    offerPriceMinor: body.offerPriceMinor,
  });
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const values: Record<string, unknown> = {
    id,
    ...body,
    ...pricing,
    approvalStatus: "pending",
    status: "pending",
    available: body.available ?? true,
    createdBy: c.get("user").uid,
    createdAt: now,
    updatedBy: c.get("user").uid,
    updatedAt: now,
  };
  await createDocument(c.env, collection, id, values);
  await auditMutation(c.env, c.get("user"), "listing.create", collection, id, {
    serviceKey: body.serviceKey,
    universityId: String(body.universityId ?? ""),
  });
  return c.json({ data: { id, collection, ...values } }, 201);
});

adminListingRoutes.patch("/:id/status", async (c) => {
  const id = c.req.param("id");
  const raw = await c.req.json();
  return updateListing(c, id, raw);
});

adminListingRoutes.patch("/:id", async (c) => updateListing(c, c.req.param("id"), await c.req.json()));
adminListingRoutes.post("/:id", async (c) => updateListing(c, c.req.param("id"), await c.req.json()));
adminListingRoutes.delete("/:id", async (c) => removeListing(c, c.req.param("id")));

// Legacy action routes kept for older admin screens.
for (const action of Object.keys(ACTIONS) as (keyof typeof ACTIONS)[]) {
  adminListingRoutes.post(`/:id/${action}`, async (c) => {
    const body = await c.req.json().catch(() => ({}));
    return updateListing(c, c.req.param("id"), { ...(body as Record<string, unknown>), action });
  });
}

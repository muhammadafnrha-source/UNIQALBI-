// Provider-scoped listing management. Every request re-checks the provider role,
// active+approved profile, university and assigned service categories.
//
// Client contract (Provider Dashboard):
//   GET    /api/provider/me
//   GET    /api/provider/listings
//   POST   /api/provider/listings
//   PATCH  /api/provider/listings  { id, ...editableFields }
//   DELETE /api/provider/listings?id=...
// The /listings/:id variants are kept for compatibility.
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables, ProviderProfile } from "../types";
import { Errors } from "../types";
import {
  assertProviderCategoryAssignment,
  canonicalServiceKey,
  requireActiveProvider,
} from "../middleware/auth";
import { isFoodCategoryKey, isSupportedServiceKey } from "../services/catalog";
import {
  auditMutation,
  createDocument,
  getDocument,
  listDocuments,
  patchDocument,
} from "../services/firestoreDocs";

export const providerRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
providerRoutes.use("*", requireActiveProvider);

export const MAX_PRICE_MINOR = 100_000_000;

const optionalUrl = z.union([z.string().url().max(1000), z.literal("")]);

/** Repeatable choice/detail structures are opaque JSON to the Worker. */
const detailList = z.array(z.unknown()).max(100);

const detailFields = {
  ingredients: detailList.optional(),
  allergens: detailList.optional(),
  variations: detailList.optional(),
  addons: detailList.optional(),
  stock: z.number().int().min(0).optional(),
  prepTimeMinutes: z.number().int().min(0).max(1440).optional(),
  mealSchedule: z.union([detailList, z.record(z.unknown())]).optional(),
};

const pricingFields = {
  originalPriceMinor: z.number().int().min(1).max(MAX_PRICE_MINOR),
  offerPriceMinor: z.number().int().min(1).max(MAX_PRICE_MINOR).nullable().optional(),
};

const listingSchema = z.object({
  serviceKey: z.string().min(1).max(64),
  // universityId is deliberately absent: the Worker derives it from the user.
  categoryId: z.string().max(128).optional(),
  title: z.string().min(1).max(160),
  description: z.string().max(5000).optional(),
  // Empty string is allowed: dashboards clear the image before uploading a new one.
  imageUrl: optionalUrl.optional(),
  available: z.boolean().default(true),
  currency: z.string().length(3).toUpperCase(),
  ...pricingFields,
  ...detailFields,
});

const patchSchema = listingSchema.partial();
const idSchema = z.object({ id: z.string().min(1).max(128) });

interface PricingFallback {
  originalPriceMinor?: number | null;
  offerPriceMinor?: number | null;
  priceMinor?: number | null;
}

function asMinor(value: unknown): number | null {
  if (typeof value !== "number" || !Number.isFinite(value)) return null;
  return Math.trunc(value);
}

/**
 * priceMinor is always server-derived from original/offer. A client-supplied
 * `priceMinor` is stripped by the zod schemas and can never win.
 */
export function resolvePricing(
  input: { originalPriceMinor?: number | undefined; offerPriceMinor?: number | null | undefined },
  fallback: PricingFallback | null = null,
): { originalPriceMinor: number; offerPriceMinor: number | null; priceMinor: number } {
  const original =
    input.originalPriceMinor ?? asMinor(fallback?.originalPriceMinor) ?? asMinor(fallback?.priceMinor);
  if (original === null || original <= 0 || original > MAX_PRICE_MINOR) {
    throw Errors.validation("originalPriceMinor must be between 1 and 100000000");
  }
  const offer =
    input.offerPriceMinor === undefined
      ? asMinor(fallback?.offerPriceMinor)
      : input.offerPriceMinor;
  if (offer !== null && (offer <= 0 || offer > original)) {
    throw Errors.validation("offerPriceMinor must be greater than 0 and no more than originalPriceMinor");
  }
  return {
    originalPriceMinor: original,
    offerPriceMinor: offer,
    priceMinor: offer ?? original,
  };
}

function profile(c: any): ProviderProfile {
  const value = c.get("providerProfile") as ProviderProfile | undefined;
  if (!value) throw Errors.forbidden("Provider profile unavailable");
  return value;
}

/** Claims first, provider profile fallback; requireActiveProvider rejects mismatches. */
function providerUniversity(c: any, p: ProviderProfile): string {
  const universityId = c.get("user")?.universityId ?? p.universityId;
  if (!universityId) throw Errors.forbidden("No university scope");
  if (p.universityId && p.universityId !== universityId) {
    throw Errors.forbidden("Listing university does not match provider");
  }
  return universityId;
}

async function checkScope(c: any, serviceKey: string, categoryId?: string | null) {
  const p = profile(c);
  providerUniversity(c, p);
  await assertProviderCategoryAssignment(c, serviceKey, categoryId);
}

/**
 * Food categories are live Firestore documents; seeded ids are also accepted
 * for projects that have no custom meal categories yet.
 */
async function assertCategoryId(c: any, serviceKey: string, categoryId?: string | null) {
  const key = canonicalServiceKey(serviceKey);
  if (!key || !isSupportedServiceKey(key)) {
    throw Errors.validation("Unsupported service category");
  }
  if (!categoryId || !categoryId.trim()) {
    throw Errors.validation("categoryId is required for a selected category");
  }
  if (key === "food") {
    if (isFoodCategoryKey(categoryId)) return;
    const docs = await listDocuments(c.env, "food_categories?pageSize=500").catch(() => []);
    if (!docs.some((doc) => String(doc.id ?? doc.key ?? "") === categoryId)) {
      throw Errors.validation("Invalid food category");
    }
  }
}

/** Flat listing shape consumed by ServiceListing.fromJson in the dashboards. */
export function listingView(id: string, values: Record<string, any>) {
  return {
    id,
    serviceKey: String(values.serviceKey ?? ""),
    providerId: String(values.providerId ?? values.vendorId ?? ""),
    vendorId: String(values.vendorId ?? values.providerId ?? ""),
    universityId: String(values.universityId ?? ""),
    categoryId: String(values.categoryId ?? ""),
    title: String(values.title ?? ""),
    description: String(values.description ?? ""),
    imageUrl: String(values.imageUrl ?? ""),
    originalPriceMinor: Number(values.originalPriceMinor ?? values.priceMinor ?? 0),
    offerPriceMinor: values.offerPriceMinor === null || values.offerPriceMinor === undefined
      ? null
      : Number(values.offerPriceMinor),
    priceMinor: Number(values.priceMinor ?? values.offerPriceMinor ?? values.originalPriceMinor ?? 0),
    currency: String(values.currency ?? "LKR"),
    available: values.available !== false,
    approvalStatus: String(values.approvalStatus ?? "pending"),
    status: String(values.status ?? "pending"),
    ingredients: values.ingredients ?? [],
    allergens: values.allergens ?? [],
    variations: values.variations ?? [],
    addons: values.addons ?? [],
    stock: values.stock ?? null,
    prepTimeMinutes: values.prepTimeMinutes ?? null,
    mealSchedule: values.mealSchedule ?? null,
    ...(values.createdAt ? { createdAt: values.createdAt } : {}),
    ...(values.updatedAt ? { updatedAt: values.updatedAt } : {}),
  };
}

providerRoutes.get("/me", async (c) => {
  const p = profile(c);
  return c.json({
    data: {
      uid: p.uid,
      email: p.email ?? "",
      displayName: p.displayName,
      universityId: p.universityId ?? "",
      serviceCategoryKeys: p.serviceCategoryKeys,
      serviceCategoryIds: p.serviceCategoryIds,
      status: p.status,
      approved: p.approved,
    },
  });
});

providerRoutes.get("/listings", async (c) => {
  const p = profile(c);
  const status = c.req.query("approvalStatus");
  const docs = await listDocuments(c.env, "service_listings?pageSize=1000");
  const data = docs
    .filter((d) => d.providerId === p.uid || d.vendorId === p.uid)
    .filter((d) => !status || d.approvalStatus === status)
    .filter((d) => !d.universityId || d.universityId === p.universityId)
    .map((d) => listingView(String(d.id ?? ""), d));
  return c.json({ data });
});

providerRoutes.get("/listings/:id", async (c) => {
  const p = profile(c);
  const id = c.req.param("id");
  const doc = await getDocument(c.env, `service_listings/${encodeURIComponent(id)}`);
  if (!doc || (doc.providerId !== p.uid && doc.vendorId !== p.uid)) {
    throw Errors.notFound("Listing not found");
  }
  return c.json({ data: listingView(id, doc) });
});

providerRoutes.post("/listings", async (c) => {
  const p = profile(c);
  const user = c.get("user");
  const parsed = listingSchema.safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid listing", parsed.error.flatten());
  const body = parsed.data;
  const universityId = providerUniversity(c, p);
  await checkScope(c, body.serviceKey, body.categoryId);
  await assertCategoryId(c, body.serviceKey, body.categoryId);
  const pricing = resolvePricing({
    originalPriceMinor: body.originalPriceMinor,
    offerPriceMinor: body.offerPriceMinor,
  });
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const values: Record<string, unknown> = {
    id,
    ...body,
    ...pricing,
    universityId,
    providerId: p.uid,
    vendorId: p.uid,
    // Provider listings are published immediately so the Student Food stream
    // receives them without an admin moderation round-trip.
    approvalStatus: "approved",
    status: "active",
    createdBy: user.uid,
    createdAt: now,
    updatedBy: user.uid,
    updatedAt: now,
  };
  await createDocument(c.env, "service_listings", id, values);
  await auditMutation(c.env, user, "provider.listing.create", "service_listing", id, {
    serviceKey: body.serviceKey,
    universityId,
  });
  return c.json({ data: listingView(id, values) }, 201);
});

async function updateListing(c: any, id: string, body: unknown) {
  const p = profile(c);
  const user = c.get("user");
  const doc = await getDocument(c.env, `service_listings/${encodeURIComponent(id)}`);
  if (!doc || (doc.providerId !== p.uid && doc.vendorId !== p.uid)) {
    throw Errors.notFound("Listing not found");
  }
  const parsed = patchSchema.safeParse(body);
  if (!parsed.success) throw Errors.validation("Invalid listing", parsed.error.flatten());
  const patch = { ...parsed.data };
  // `available` defaults to true for creates; a content-only patch must never
  // turn an unavailable listing back on.
  if (!body || typeof body !== "object" || !("available" in body)) delete patch.available;
  const serviceKey = String(patch.serviceKey ?? doc.serviceKey ?? "");
  const categoryId = patch.categoryId === undefined ? String(doc.categoryId ?? "") : patch.categoryId;
  providerUniversity(c, p);
  await checkScope(c, serviceKey, categoryId);
  if (patch.categoryId !== undefined) {
    await assertCategoryId(c, serviceKey, patch.categoryId);
  }
  const pricing = resolvePricing(
    {
      originalPriceMinor: patch.originalPriceMinor,
      offerPriceMinor: patch.offerPriceMinor,
    },
    doc,
  );
  const now = new Date().toISOString();
  const values: Record<string, unknown> = {
    ...patch,
    ...pricing,
    // Provider listings are published immediately so the Student Food stream
    // receives them without an admin moderation round-trip.
    approvalStatus: "approved",
    status: "active",
    updatedBy: user.uid,
    updatedAt: now,
  };
  await patchDocument(c.env, `service_listings/${encodeURIComponent(id)}`, values);
  await auditMutation(c.env, user, "provider.listing.update", "service_listing", id, {
    fields: Object.keys(patch).join(","),
  });
  return c.json({ data: listingView(id, { ...doc, ...values }) });
}

async function removeListing(c: any, id: string) {
  const p = profile(c);
  const user = c.get("user");
  const doc = await getDocument(c.env, `service_listings/${encodeURIComponent(id)}`);
  if (!doc || (doc.providerId !== p.uid && doc.vendorId !== p.uid)) {
    throw Errors.notFound("Listing not found");
  }
  const values = {
    approvalStatus: "removed",
    status: "removed",
    available: false,
    updatedBy: user.uid,
    updatedAt: new Date().toISOString(),
  };
  await patchDocument(c.env, `service_listings/${encodeURIComponent(id)}`, values);
  await auditMutation(c.env, user, "provider.listing.remove", "service_listing", id);
  return c.json({ data: listingView(id, { ...doc, ...values }) });
}

// Dashboard shape: id travels in the JSON body / query string.
providerRoutes.patch("/listings", async (c) => {
  const raw = await c.req.json().catch(() => null);
  const parsed = idSchema.safeParse(raw);
  if (!parsed.success) throw Errors.validation("A listing id is required");
  const { id: _id, ...patch } = raw as Record<string, unknown>;
  return updateListing(c, parsed.data.id, patch);
});

providerRoutes.delete("/listings", async (c) => {
  const id = c.req.query("id");
  if (!id || id.length > 128) throw Errors.validation("A listing id is required");
  return removeListing(c, id);
});

// Compatibility variants with the id in the path.
providerRoutes.patch("/listings/:id", async (c) =>
  updateListing(c, c.req.param("id"), await c.req.json()),
);
providerRoutes.delete("/listings/:id", async (c) => removeListing(c, c.req.param("id")));

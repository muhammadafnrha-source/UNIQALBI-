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
import { assertProviderCategory, requireActiveProvider } from "../middleware/auth";
import { isFoodCategoryKey } from "../services/catalog";
import {
  auditMutation,
  createDocument,
  getDocument,
  listDocuments,
  patchDocument,
} from "../services/firestoreDocs";

export const providerRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
providerRoutes.use("*", requireActiveProvider);

const optionalUrl = z.union([z.string().url().max(1000), z.literal("")]);

const listingSchema = z.object({
  serviceKey: z.string().min(1).max(64),
  universityId: z.string().min(1).max(128),
  categoryId: z.string().max(128).optional(),
  title: z.string().min(1).max(160),
  description: z.string().max(5000).optional(),
  // Empty string is allowed: dashboards clear the image before uploading a new one.
  imageUrl: optionalUrl.optional(),
  priceMinor: z.number().int().min(0).max(100_000_000),
  currency: z.string().length(3).toUpperCase(),
  available: z.boolean().default(true),
});

const patchSchema = listingSchema.partial();
const idSchema = z.object({ id: z.string().min(1).max(128) });

function profile(c: any): ProviderProfile {
  const value = c.get("providerProfile") as ProviderProfile | undefined;
  if (!value) throw Errors.forbidden("Provider profile unavailable");
  return value;
}

function checkScope(p: ProviderProfile, universityId: string, serviceKey: string) {
  if (!p.universityId || p.universityId !== universityId) {
    throw Errors.forbidden("Listing university does not match provider");
  }
  assertProviderCategory(p, serviceKey);
}

/** Flat listing shape consumed by ServiceListing.fromJson in the dashboards. */
function listingView(id: string, values: Record<string, any>) {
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
    priceMinor: Number(values.priceMinor ?? 0),
    currency: String(values.currency ?? "LKR"),
    available: values.available !== false,
    approvalStatus: String(values.approvalStatus ?? "pending"),
    status: String(values.status ?? "pending"),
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
  checkScope(p, body.universityId, body.serviceKey);
  if (body.serviceKey === "food" && body.categoryId && !isFoodCategoryKey(body.categoryId)) {
    throw Errors.validation("Invalid food category");
  }
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const values: Record<string, unknown> = {
    id,
    ...body,
    universityId: p.universityId,
    providerId: p.uid,
    vendorId: p.uid,
    approvalStatus: "pending",
    status: "pending",
    createdBy: user.uid,
    createdAt: now,
    updatedBy: user.uid,
    updatedAt: now,
  };
  await createDocument(c.env, "service_listings", id, values);
  await auditMutation(c.env, user, "provider.listing.create", "service_listing", id, {
    serviceKey: body.serviceKey,
    universityId: p.universityId ?? "",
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
  const patch = parsed.data;
  const serviceKey = String(patch.serviceKey ?? doc.serviceKey ?? "");
  const universityId = String(patch.universityId ?? doc.universityId ?? p.universityId ?? "");
  checkScope(p, universityId, serviceKey);
  if (serviceKey === "food" && patch.categoryId && !isFoodCategoryKey(String(patch.categoryId))) {
    throw Errors.validation("Invalid food category");
  }
  const now = new Date().toISOString();
  const values: Record<string, unknown> = {
    ...patch,
    approvalStatus: "pending",
    status: "pending",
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

// src/routes/accommodation.ts
// Accommodation listings are approved by the Worker; student requests are
// tenant-scoped to the listing's university.
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import { assertUniversityScope, ADMIN_ROLES } from "../middleware/auth";
import { privilegedFetch } from "../services/firestore";

export const accommodationRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

function isPlatform(role: string): boolean {
  return role === "super_admin" || role === "platform_admin";
}

function canReadListing(user: { uid: string; role: string }, listing: any): boolean {
  const f = listing?.fields ?? {};
  if (f.status?.stringValue === "approved") return true;
  if ((ADMIN_ROLES as readonly string[]).includes(user.role)) return true;
  return f.providerId?.stringValue === user.uid || f.vendorId?.stringValue === user.uid;
}

accommodationRoutes.get("/listings", async (c) => {
  const user = c.get("user");
  const requested = c.req.query("universityId");
  const type = c.req.query("type");
  const maxPrice = c.req.query("maxPrice");
  assertUniversityScope(user, requested ?? undefined);

  const res = await privilegedFetch(c.env, "accommodation_listings?pageSize=500");
  if (!res.ok) return c.json({ data: [] });
  const d = (await res.json()) as { documents?: any[] };
  const scope = requested ?? (isPlatform(user.role) ? undefined : user.universityId);
  let docs = (d.documents ?? []).filter((x) => x.fields?.status?.stringValue === "approved");
  docs = docs.filter((x) => {
    const universityId = x.fields?.universityId?.stringValue as string | undefined;
    if (!universityId) return true;
    return !scope || universityId === scope;
  });
  if (type) docs = docs.filter((x) => x.fields?.type?.stringValue === type);
  if (maxPrice) {
    docs = docs.filter((x) => parseInt(x.fields?.priceMinor?.integerValue ?? "0", 10) <= parseInt(maxPrice, 10));
  }
  return c.json({ data: docs });
});

accommodationRoutes.get("/listings/:id", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const res = await privilegedFetch(c.env, `accommodation_listings/${encodeURIComponent(id)}`);
  if (!res.ok || !canReadListing(user, await res.clone().json())) {
    throw Errors.notFound("Listing not found");
  }
  const doc = (await res.json()) as any;
  const universityId = doc.fields?.universityId?.stringValue as string | undefined;
  if (universityId) assertUniversityScope(user, universityId);
  return c.json({ data: doc });
});

const reqSchema = z.object({ listingId: z.string().min(1).max(128), message: z.string().max(500).optional() });
accommodationRoutes.post("/requests", async (c) => {
  const user = c.get("user");
  const parsed = reqSchema.safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid request", parsed.error.flatten());
  const listingRes = await privilegedFetch(
    c.env,
    `accommodation_listings/${encodeURIComponent(parsed.data.listingId)}`,
  );
  if (!listingRes.ok) throw Errors.notFound("Listing not found");
  const listing = (await listingRes.json()) as any;
  const lf = listing.fields ?? {};
  if (lf.status?.stringValue !== "approved") throw Errors.validation("Listing is not available");
  const universityId = lf.universityId?.stringValue as string | undefined;
  assertUniversityScope(user, universityId ?? undefined);
  if (!isPlatform(user.role) && universityId && universityId !== user.universityId) {
    throw Errors.forbidden("Cross-university request denied");
  }

  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const doc = {
    fields: {
      id: { stringValue: id },
      listingId: { stringValue: parsed.data.listingId },
      studentId: { stringValue: user.uid },
      universityId: universityId ? { stringValue: universityId } : { nullValue: null },
      providerId: lf.providerId ?? { nullValue: null },
      status: { stringValue: "pending" },
      message: parsed.data.message ? { stringValue: parsed.data.message } : { nullValue: null },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await privilegedFetch(c.env, `accommodation_requests?documentId=${id}`, {
    method: "POST",
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to create request");
  return c.json({ data: { id, status: "pending" } }, 201);
});

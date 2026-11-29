// src/routes/universities.ts
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import { privilegedFetch } from "../services/firestore";

export const universityRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

/** Convert a raw Firestore REST document into the flat shape Dart models use. */
function flattenUniversity(doc: any) {
  const fields = doc?.fields ?? {};
  const domains = fields.emailDomains?.arrayValue?.values;
  return {
    id: fields.id?.stringValue ?? doc?.name?.split("/").pop() ?? "",
    name: fields.name?.stringValue ?? "",
    slug: fields.slug?.stringValue ?? "",
    description: fields.description?.stringValue,
    logoUrl: fields.logoUrl?.stringValue,
    bannerUrl: fields.bannerUrl?.stringValue,
    status: fields.status?.stringValue ?? "active",
    emailDomains: Array.isArray(domains)
      ? domains.map((v: any) => v.stringValue).filter(Boolean)
      : [],
    createdAt: fields.createdAt?.timestampValue,
    updatedAt: fields.updatedAt?.timestampValue,
  };
}

// Public list. Uses the Worker service account so the endpoint works without
// exposing a Firestore Web API key, and returns a stable, flat response.
universityRoutes.get("/", async (c) => {
  const search = (c.req.query("search") ?? "").trim().toLowerCase();
  const limit = Math.min(parseInt(c.req.query("limit") ?? "100", 10) || 100, 200);
  const pageToken = c.req.query("pageToken");
  // Keep the raw list query simple; Firestore REST ordering is applied by the
  // client below so this endpoint works without an index or query-param quirks.
  const params = new URLSearchParams({ pageSize: String(limit) });
  if (pageToken) params.set("pageToken", pageToken);

  const res = await privilegedFetch(c.env, `universities?${params.toString()}`);
  if (!res.ok) throw Errors.internal("Failed to fetch universities");
  const data = (await res.json()) as { documents?: any[]; nextPageToken?: string };

  let universities = (data.documents ?? [])
    .map(flattenUniversity)
    .filter((u) => u.status !== "inactive" && u.name.length > 0);
  if (search) {
    universities = universities.filter(
      (u) => u.name.toLowerCase().includes(search) || u.slug.toLowerCase().includes(search),
    );
  }
  universities.sort((a, b) => a.name.localeCompare(b.name));
  return c.json({ data: universities, nextCursor: data.nextPageToken ?? null });
});

universityRoutes.get("/:id", async (c) => {
  const id = c.req.param("id");
  const res = await privilegedFetch(c.env, `universities/${encodeURIComponent(id)}`);
  if (!res.ok) throw Errors.notFound("University not found");
  return c.json({ data: flattenUniversity(await res.json()) });
});

// Admin mutations are under /admin/universities (handled in admin routes)
const createSchema = z.object({
  name: z.string().min(2),
  slug: z.string().min(2),
  description: z.string().optional(),
  location: z.object({ address: z.string(), lat: z.number().optional(), lng: z.number().optional() }).optional(),
  contact: z.object({ phone: z.string().optional(), email: z.string().email().optional(), website: z.string().url().optional() }).optional(),
  emailDomains: z.array(z.string()).optional(),
  status: z.enum(["active", "inactive"]).default("active"),
});
export { createSchema };

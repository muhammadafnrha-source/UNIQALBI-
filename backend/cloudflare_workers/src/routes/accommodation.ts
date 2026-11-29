// src/routes/accommodation.ts
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";

export const accommodationRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
const FS = (env: Env) => `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;

accommodationRoutes.get("/listings", async (c) => {
  const universityId = c.req.query("universityId");
  const type = c.req.query("type");
  const maxPrice = c.req.query("maxPrice");
  const res = await fetch(`${FS(c.env)}/accommodation_listings?pageSize=100`);
  if (!res.ok) return c.json({ data: [] });
  const d = (await res.json()) as { documents?: any[] };
  let docs = d.documents ?? [];
  docs = docs.filter((x) => x.fields?.status?.stringValue === "approved");
  if (universityId) docs = docs.filter((x) => x.fields?.universityId?.stringValue === universityId);
  if (type) docs = docs.filter((x) => x.fields?.type?.stringValue === type);
  if (maxPrice) docs = docs.filter((x) => parseInt(x.fields?.priceMinor?.integerValue ?? "0", 10) <= parseInt(maxPrice, 10));
  return c.json({ data: docs });
});

accommodationRoutes.get("/listings/:id", async (c) => {
  const id = c.req.param("id");
  const res = await fetch(`${FS(c.env)}/accommodation_listings/${id}`);
  if (!res.ok) throw Errors.notFound("Listing not found");
  return c.json({ data: await res.json() });
});

const reqSchema = z.object({ listingId: z.string(), message: z.string().max(500).optional() });
accommodationRoutes.post("/requests", async (c) => {
  const user = c.get("user");
  const body = await c.req.json();
  const parsed = reqSchema.safeParse(body);
  if (!parsed.success) throw Errors.validation("Invalid request", parsed.error.flatten());
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const doc = {
    fields: {
      id: { stringValue: id },
      listingId: { stringValue: parsed.data.listingId },
      studentId: { stringValue: user.uid },
      status: { stringValue: "pending" },
      message: parsed.data.message ? { stringValue: parsed.data.message } : { nullValue: null },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await fetch(`${FS(c.env)}/accommodation_requests?documentId=${id}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to create request");
  return c.json({ data: { id, status: "pending" } }, 201);
});

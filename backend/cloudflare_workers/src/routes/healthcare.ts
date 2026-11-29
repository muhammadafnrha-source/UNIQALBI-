// src/routes/healthcare.ts
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";

export const healthcareRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
const FS = (env: Env) => `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;

healthcareRoutes.get("/providers", async (c) => {
  const res = await fetch(`${FS(c.env)}/healthcare_providers?pageSize=100`);
  if (!res.ok) return c.json({ data: [] });
  const d = (await res.json()) as { documents?: unknown[] };
  return c.json({ data: (d.documents ?? []).filter((x: any) => x.fields?.status?.stringValue === "verified") });
});

healthcareRoutes.get("/listings", async (c) => {
  const res = await fetch(`${FS(c.env)}/medical_listings?pageSize=100`);
  if (!res.ok) return c.json({ data: [] });
  const d = (await res.json()) as { documents?: unknown[] };
  return c.json({ data: d.documents ?? [] });
});

const apptSchema = z.object({
  providerId: z.string(),
  universityId: z.string().optional(),
  scheduledAt: z.string(),
  notes: z.string().max(500).optional(),
});
healthcareRoutes.post("/appointments", async (c) => {
  const user = c.get("user");
  const body = await c.req.json();
  const parsed = apptSchema.safeParse(body);
  if (!parsed.success) throw Errors.validation("Invalid appointment", parsed.error.flatten());
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const doc = {
    fields: {
      id: { stringValue: id },
      studentId: { stringValue: user.uid },
      providerId: { stringValue: parsed.data.providerId },
      universityId: parsed.data.universityId ? { stringValue: parsed.data.universityId } : { nullValue: null },
      scheduledAt: { timestampValue: parsed.data.scheduledAt },
      status: { stringValue: "requested" },
      notes: parsed.data.notes ? { stringValue: parsed.data.notes } : { nullValue: null },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await fetch(`${FS(c.env)}/medical_appointments?documentId=${id}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to create appointment");
  return c.json({ data: { id, status: "requested" } }, 201);
});

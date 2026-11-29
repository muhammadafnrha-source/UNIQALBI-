// src/routes/healthcare.ts
// Healthcare listings and appointments are tenant-scoped; only verified
// providers may accept appointments.
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import { assertUniversityScope } from "../middleware/auth";
import { privilegedFetch } from "../services/firestore";

export const healthcareRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

function isPlatform(role: string): boolean {
  return role === "super_admin" || role === "platform_admin";
}

async function query(env: Env, structuredQuery: Record<string, unknown>): Promise<any[]> {
  const res = await privilegedFetch(env, ":runQuery", {
    method: "POST",
    body: JSON.stringify({ structuredQuery }),
  });
  if (!res.ok) return [];
  const rows = (await res.json()) as { document?: any }[];
  return rows.map((r) => r.document).filter(Boolean);
}

healthcareRoutes.get("/providers", async (c) => {
  const user = c.get("user");
  const universityId = c.req.query("universityId");
  assertUniversityScope(user, universityId ?? undefined);
  const docs = await query(c.env, {
    from: [{ collectionId: "healthcare_providers" }],
    limit: 100,
  });
  const data = docs
    .filter((d) => d.fields?.status?.stringValue === "verified")
    .filter((d) => {
      const scoped = d.fields?.universityId?.stringValue as string | undefined;
      if (!scoped) return true;
      if (isPlatform(user.role)) return !universityId || universityId === scoped;
      return scoped === (universityId ?? user.universityId);
    });
  return c.json({ data });
});

healthcareRoutes.get("/listings", async (c) => {
  const user = c.get("user");
  const universityId = c.req.query("universityId");
  assertUniversityScope(user, universityId ?? undefined);
  const docs = await query(c.env, {
    from: [{ collectionId: "medical_listings" }],
    limit: 100,
  });
  const data = docs
    .filter((d) => {
      const status = d.fields?.status?.stringValue;
      return !status || status === "approved" || status === "active";
    })
    .filter((d) => {
      const scoped = d.fields?.universityId?.stringValue as string | undefined;
      if (!scoped) return true;
      if (isPlatform(user.role)) return !universityId || universityId === scoped;
      return scoped === (universityId ?? user.universityId);
    });
  return c.json({ data });
});

const apptSchema = z.object({
  providerId: z.string().min(1).max(128),
  universityId: z.string().min(1).max(128),
  scheduledAt: z.string().datetime().or(z.string().min(1)),
  notes: z.string().max(500).optional(),
});

healthcareRoutes.post("/appointments", async (c) => {
  const user = c.get("user");
  const parsed = apptSchema.safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid appointment", parsed.error.flatten());
  const body = parsed.data;
  assertUniversityScope(user, body.universityId);
  if (!isPlatform(user.role) && body.universityId !== user.universityId) {
    throw Errors.forbidden("Cross-university appointment denied");
  }

  const providerRes = await privilegedFetch(
    c.env,
    `healthcare_providers/${encodeURIComponent(body.providerId)}`,
  );
  if (!providerRes.ok) throw Errors.notFound("Provider not found");
  const provider = (await providerRes.json()) as any;
  if (provider.fields?.status?.stringValue !== "verified") {
    throw Errors.validation("Provider is not verified");
  }
  const providerUniversity = provider.fields?.universityId?.stringValue as string | undefined;
  if (providerUniversity && providerUniversity !== body.universityId) {
    throw Errors.validation("Provider does not belong to the requested university");
  }

  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const doc = {
    fields: {
      id: { stringValue: id },
      studentId: { stringValue: user.uid },
      providerId: { stringValue: body.providerId },
      universityId: { stringValue: body.universityId },
      scheduledAt: { timestampValue: body.scheduledAt },
      status: { stringValue: "requested" },
      notes: body.notes ? { stringValue: body.notes } : { nullValue: null },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await privilegedFetch(c.env, `medical_appointments?documentId=${id}`, {
    method: "POST",
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to create appointment");
  return c.json({ data: { id, status: "requested" } }, 201);
});

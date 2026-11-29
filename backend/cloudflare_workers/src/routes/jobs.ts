// src/routes/jobs.ts
// Approved jobs are public within a university; applications are written by
// the Worker with server-controlled identity and university scope.
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import { assertUniversityScope, ADMIN_ROLES } from "../middleware/auth";
import { privilegedFetch } from "../services/firestore";

export const jobRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

function isPlatform(role: string): boolean {
  return role === "super_admin" || role === "platform_admin";
}

function isAdmin(role: string): boolean {
  return (ADMIN_ROLES as readonly string[]).includes(role);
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

jobRoutes.get("/", async (c) => {
  const user = c.get("user");
  const requested = c.req.query("universityId");
  const category = c.req.query("category");
  const type = c.req.query("type");
  assertUniversityScope(user, requested ?? undefined);
  const docs = await query(c.env, {
    from: [{ collectionId: "job_listings" }],
    limit: 100,
  });
  const scope = requested ?? (isPlatform(user.role) ? undefined : user.universityId);
  const data = docs
    .filter((d) => d.fields?.status?.stringValue === "approved")
    .filter((d) => {
      const scoped = d.fields?.universityId?.stringValue as string | undefined;
      if (!scoped) return true; // campus-agnostic role
      return !scope || scoped === scope;
    })
    .filter((d) => !category || d.fields?.category?.stringValue === category)
    .filter((d) => !type || d.fields?.type?.stringValue === type);
  return c.json({ data });
});

// Register before /:id so the literal path is not captured as an id.
jobRoutes.get("/applications", async (c) => {
  const user = c.get("user");
  const requested = c.req.query("universityId");
  assertUniversityScope(user, requested ?? undefined);
  const filters: any[] = [];
  if (!isPlatform(user.role)) {
    const scope = requested ?? user.universityId;
    if (scope) {
      filters.push({
        fieldFilter: { field: { fieldPath: "universityId" }, op: "EQUAL", value: { stringValue: scope } },
      });
    }
    if (!isAdmin(user.role)) {
      filters.push({
        fieldFilter: { field: { fieldPath: "studentId" }, op: "EQUAL", value: { stringValue: user.uid } },
      });
    }
  } else if (requested) {
    filters.push({
      fieldFilter: { field: { fieldPath: "universityId" }, op: "EQUAL", value: { stringValue: requested } },
    });
  }
  const docs = await query(c.env, {
    from: [{ collectionId: "job_applications" }],
    ...(filters.length === 1 ? { where: filters[0] } : {}),
    ...(filters.length > 1 ? { where: { compositeFilter: { op: "AND", filters } } } : {}),
    orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
    limit: 50,
  });
  return c.json({ data: docs });
});

jobRoutes.get("/:id", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const res = await privilegedFetch(c.env, `job_listings/${encodeURIComponent(id)}`);
  if (!res.ok) throw Errors.notFound("Job not found");
  const doc = (await res.json()) as any;
  const f = doc.fields ?? {};
  const owner = f.employerId?.stringValue === user.uid || f.providerId?.stringValue === user.uid;
  if (f.status?.stringValue !== "approved" && !isAdmin(user.role) && !owner) {
    throw Errors.notFound("Job not found");
  }
  const universityId = f.universityId?.stringValue as string | undefined;
  if (universityId) assertUniversityScope(user, universityId);
  return c.json({ data: doc });
});

const applySchema = z.object({
  cvUrl: z.string().url(),
  coverLetter: z.string().max(2000).optional(),
});

jobRoutes.post("/:id/apply", async (c) => {
  const user = c.get("user");
  const jobId = c.req.param("id");
  const parsed = applySchema.safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid application", parsed.error.flatten());

  const jobRes = await privilegedFetch(c.env, `job_listings/${encodeURIComponent(jobId)}`);
  if (!jobRes.ok) throw Errors.notFound("Job not found");
  const job = (await jobRes.json()) as any;
  if (job.fields?.status?.stringValue !== "approved") throw Errors.validation("Job is not open");
  const universityId = job.fields?.universityId?.stringValue as string | undefined;
  assertUniversityScope(user, universityId ?? undefined);
  if (!isPlatform(user.role) && universityId && universityId !== user.universityId) {
    throw Errors.forbidden("Cross-university application denied");
  }

  const existing = await query(c.env, {
    from: [{ collectionId: "job_applications" }],
    where: {
      compositeFilter: {
        op: "AND",
        filters: [
          { fieldFilter: { field: { fieldPath: "jobId" }, op: "EQUAL", value: { stringValue: jobId } } },
          { fieldFilter: { field: { fieldPath: "studentId" }, op: "EQUAL", value: { stringValue: user.uid } } },
        ],
      },
    },
    limit: 1,
  });
  if (existing.length > 0) throw Errors.conflict("Already applied");

  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const doc = {
    fields: {
      id: { stringValue: id },
      jobId: { stringValue: jobId },
      studentId: { stringValue: user.uid },
      universityId: universityId ? { stringValue: universityId } : { nullValue: null },
      employerId: job.fields?.employerId ?? { nullValue: null },
      cvUrl: { stringValue: parsed.data.cvUrl },
      coverLetter: parsed.data.coverLetter
        ? { stringValue: parsed.data.coverLetter }
        : { nullValue: null },
      status: { stringValue: "submitted" },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await privilegedFetch(c.env, `job_applications?documentId=${id}`, {
    method: "POST",
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to submit application");
  return c.json({ data: { id, status: "submitted" } }, 201);
});

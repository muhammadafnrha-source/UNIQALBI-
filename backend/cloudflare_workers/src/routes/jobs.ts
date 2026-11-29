// src/routes/jobs.ts
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";

export const jobRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
const FS = (env: Env) => `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;

jobRoutes.get("/", async (c) => {
  const universityId = c.req.query("universityId");
  const category = c.req.query("category");
  const type = c.req.query("type");
  const res = await fetch(`${FS(c.env)}/job_listings?pageSize=100`);
  if (!res.ok) return c.json({ data: [] });
  const d = (await res.json()) as { documents?: any[] };
  let docs = (d.documents ?? []).filter((x: any) => x.fields?.status?.stringValue === "approved");
  if (universityId) docs = docs.filter((x: any) => x.fields?.universityId?.stringValue === universityId || !x.fields?.universityId?.stringValue);
  if (category) docs = docs.filter((x: any) => x.fields?.category?.stringValue === category);
  if (type) docs = docs.filter((x: any) => x.fields?.type?.stringValue === type);
  return c.json({ data: docs });
});

jobRoutes.get("/:id", async (c) => {
  const id = c.req.param("id");
  const res = await fetch(`${FS(c.env)}/job_listings/${id}`);
  if (!res.ok) throw Errors.notFound("Job not found");
  return c.json({ data: await res.json() });
});

const applySchema = z.object({ jobId: z.string(), cvUrl: z.string().url(), coverLetter: z.string().max(2000).optional() });
jobRoutes.post("/:id/apply", async (c) => {
  const user = c.get("user");
  const jobId = c.req.param("id");
  const body = await c.req.json();
  const parsed = applySchema.safeParse({ ...body, jobId });
  if (!parsed.success) throw Errors.validation("Invalid application", parsed.error.flatten());

  // Prevent duplicate application
  const qRes = await fetch(`${FS(c.env)}/:runQuery`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      structuredQuery: {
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
      },
    }),
  });
  const rows = (await qRes.json()) as { document?: unknown }[];
  if (rows?.[0]?.document) throw Errors.conflict("Already applied");

  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const doc = {
    fields: {
      id: { stringValue: id },
      jobId: { stringValue: jobId },
      studentId: { stringValue: user.uid },
      cvUrl: { stringValue: parsed.data.cvUrl },
      coverLetter: parsed.data.coverLetter ? { stringValue: parsed.data.coverLetter } : { nullValue: null },
      status: { stringValue: "submitted" },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await fetch(`${FS(c.env)}/job_applications?documentId=${id}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to submit application");
  return c.json({ data: { id, status: "submitted" } }, 201);
});

jobRoutes.get("/applications", async (c) => {
  const user = c.get("user");
  const body: any = {
    structuredQuery: {
      from: [{ collectionId: "job_applications" }],
      orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
      limit: 50,
    },
  };
  if (user.role === "student") {
    body.structuredQuery.where = { fieldFilter: { field: { fieldPath: "studentId" }, op: "EQUAL", value: { stringValue: user.uid } } };
  }
  const res = await fetch(`${FS(c.env)}/:runQuery`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  if (!res.ok) return c.json({ data: [] });
  const rows = (await res.json()) as { document?: unknown }[];
  return c.json({ data: rows.map((r) => r.document).filter(Boolean) });
});

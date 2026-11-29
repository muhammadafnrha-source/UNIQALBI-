// src/routes/support.ts
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";

export const supportRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
const FS = (env: Env) => `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;

supportRoutes.get("/tickets", async (c) => {
  const user = c.get("user");
  const body: any = {
    structuredQuery: {
      from: [{ collectionId: "support_tickets" }],
      orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
      limit: 50,
    },
  };
  if (user.role === "student") {
    body.structuredQuery.where = { fieldFilter: { field: { fieldPath: "userId" }, op: "EQUAL", value: { stringValue: user.uid } } };
  }
  const res = await fetch(`${FS(c.env)}/:runQuery`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  if (!res.ok) return c.json({ data: [] });
  const rows = (await res.json()) as { document?: unknown }[];
  return c.json({ data: rows.map((r) => r.document).filter(Boolean) });
});

const ticketSchema = z.object({
  category: z.string(),
  subject: z.string().min(3).max(200),
  description: z.string().min(10).max(5000),
  priority: z.enum(["low", "medium", "high", "urgent"]).default("medium"),
});
supportRoutes.post("/tickets", async (c) => {
  const user = c.get("user");
  const body = await c.req.json();
  const parsed = ticketSchema.safeParse(body);
  if (!parsed.success) throw Errors.validation("Invalid ticket", parsed.error.flatten());
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const doc = {
    fields: {
      id: { stringValue: id },
      userId: { stringValue: user.uid },
      category: { stringValue: parsed.data.category },
      subject: { stringValue: parsed.data.subject },
      description: { stringValue: parsed.data.description },
      priority: { stringValue: parsed.data.priority },
      status: { stringValue: "open" },
      messages: { arrayValue: { values: [] } },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await fetch(`${FS(c.env)}/support_tickets?documentId=${id}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to create ticket");
  return c.json({ data: { id, status: "open" } }, 201);
});

supportRoutes.post("/tickets/:id/messages", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const body = await c.req.json();
  const content = body.content as string;
  if (!content) throw Errors.validation("content required");
  // Append message (simplified: read-modify-write)
  const res = await fetch(`${FS(c.env)}/support_tickets/${id}`);
  if (!res.ok) throw Errors.notFound("Ticket not found");
  const doc = (await res.json()) as any;
  const msgs = doc.fields?.messages?.arrayValue?.values ?? [];
  msgs.push({ mapValue: { fields: { authorId: { stringValue: user.uid }, content: { stringValue: content }, createdAt: { timestampValue: new Date().toISOString() } } } });
  const now = new Date().toISOString();
  await fetch(`${FS(c.env)}/support_tickets/${id}?updateMask.fieldPaths=messages&updateMask.fieldPaths=updatedAt`, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { messages: { arrayValue: { values: msgs } }, updatedAt: { timestampValue: now } } }),
  });
  return c.json({ data: { id } });
});

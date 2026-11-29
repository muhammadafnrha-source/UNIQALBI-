// src/routes/community.ts
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";

export const communityRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
const FS = (env: Env) => `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;

communityRoutes.get("/feed", async (c) => {
  const scope = c.req.query("scope") ?? "global"; // global | university
  const universityId = c.req.query("universityId");
  const limit = Math.min(parseInt(c.req.query("limit") ?? "20", 10), 50);
  const body: any = {
    structuredQuery: {
      from: [{ collectionId: "community_posts" }],
      where: { fieldFilter: { field: { fieldPath: "status" }, op: "EQUAL", value: { stringValue: "published" } } },
      orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
      limit,
    },
  };
  const res = await fetch(`${FS(c.env)}/:runQuery`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  if (!res.ok) return c.json({ data: [], nextCursor: null });
  const rows = (await res.json()) as { document?: any }[];
  let docs = rows.map((r) => r.document).filter(Boolean) as any[];
  if (scope === "university" && universityId) docs = docs.filter((d) => d.fields?.universityId?.stringValue === universityId);
  if (scope === "global") docs = docs.filter((d) => !d.fields?.universityId?.stringValue || d.fields?.scope?.stringValue === "global");
  return c.json({ data: docs, nextCursor: null });
});

const postSchema = z.object({
  content: z.string().min(1).max(5000),
  scope: z.enum(["university", "global"]).default("university"),
  universityId: z.string().optional(),
  mediaUrls: z.array(z.string().url()).max(10).optional(),
  hashtags: z.array(z.string()).max(20).optional(),
});

communityRoutes.post("/posts", async (c) => {
  const user = c.get("user");
  const body = await c.req.json();
  const parsed = postSchema.safeParse(body);
  if (!parsed.success) throw Errors.validation("Invalid post", parsed.error.flatten());

  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const doc = {
    fields: {
      id: { stringValue: id },
      authorId: { stringValue: user.uid },
      content: { stringValue: parsed.data.content },
      scope: { stringValue: parsed.data.scope },
      universityId: parsed.data.universityId ? { stringValue: parsed.data.universityId } : { nullValue: null },
      mediaUrls: { arrayValue: { values: (parsed.data.mediaUrls ?? []).map((u) => ({ stringValue: u })) } },
      hashtags: { arrayValue: { values: (parsed.data.hashtags ?? []).map((h) => ({ stringValue: h })) } },
      likeCount: { integerValue: "0" },
      commentCount: { integerValue: "0" },
      status: { stringValue: "published" },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await fetch(`${FS(c.env)}/community_posts?documentId=${id}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to create post");
  return c.json({ data: { id } }, 201);
});

communityRoutes.post("/posts/:id/like", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  // Toggle like (simplified: increment)
  const res = await fetch(`${FS(c.env)}/community_posts/${id}`);
  if (!res.ok) throw Errors.notFound("Post not found");
  const doc = (await res.json()) as any;
  const cur = parseInt(doc.fields?.likeCount?.integerValue ?? "0", 10);
  const now = new Date().toISOString();
  await fetch(`${FS(c.env)}/community_posts/${id}?updateMask.fieldPaths=likeCount&updateMask.fieldPaths=updatedAt`, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { likeCount: { integerValue: String(cur + 1) }, updatedAt: { timestampValue: now } } }),
  });
  return c.json({ data: { liked: true } });
});

communityRoutes.post("/posts/:id/comments", async (c) => {
  const user = c.get("user");
  const postId = c.req.param("id");
  const body = await c.req.json();
  const content = body.content as string;
  if (!content || content.length > 2000) throw Errors.validation("Invalid comment");
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const doc = {
    fields: {
      id: { stringValue: id },
      postId: { stringValue: postId },
      authorId: { stringValue: user.uid },
      content: { stringValue: content },
      parentId: body.parentId ? { stringValue: body.parentId } : { nullValue: null },
      likeCount: { integerValue: "0" },
      status: { stringValue: "published" },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await fetch(`${FS(c.env)}/community_comments?documentId=${id}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to comment");
  return c.json({ data: { id } }, 201);
});

communityRoutes.post("/reports", async (c) => {
  const user = c.get("user");
  const body = await c.req.json();
  const { targetType, targetId, reason, details } = body;
  if (!targetType || !targetId || !reason) throw Errors.validation("Missing fields");
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const doc = {
    fields: {
      id: { stringValue: id },
      targetType: { stringValue: targetType },
      targetId: { stringValue: targetId },
      reporterId: { stringValue: user.uid },
      reason: { stringValue: reason },
      details: details ? { stringValue: details } : { nullValue: null },
      status: { stringValue: "pending" },
      createdAt: { timestampValue: now },
    },
  };
  const res = await fetch(`${FS(c.env)}/community_reports?documentId=${id}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to report");
  return c.json({ data: { id } }, 201);
});

// src/routes/community.ts
// Tenant-scoped community feed. All writes go through the Worker so author,
// university and parent post can be validated server-side.
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import { assertUniversityScope, getUserDoc } from "../middleware/auth";
import { privilegedFetch } from "../services/firestore";

/**
 * Author identity is materialised from users/{uid} by the Worker. Request
 * bodies are never trusted for these fields (the zod schemas below strip
 * unknown keys).
 */
export function normalizeDisplayName(value: unknown): string {
  const name = typeof value === "string" ? value.trim().slice(0, 80) : "";
  return name || "Student";
}

export async function resolveAuthorIdentity(env: Env, uid: string): Promise<{
  authorDisplayName: string;
  authorPhotoUrl: string | null;
}> {
  let doc: Record<string, any> | null = null;
  try {
    doc = await getUserDoc(env, uid);
  } catch {
    // Profile lookup is best-effort; posts still require a stable author name.
  }
  const photo = typeof doc?.photoUrl === "string" && doc.photoUrl.trim()
    ? doc.photoUrl.trim()
    : null;
  return {
    authorDisplayName: normalizeDisplayName(doc?.displayName),
    authorPhotoUrl: photo,
  };
}

export const communityRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

async function getPost(env: Env, id: string): Promise<Record<string, any>> {
  const res = await privilegedFetch(env, `community_posts/${encodeURIComponent(id)}`);
  if (!res.ok) throw Errors.notFound("Post not found");
  return (await res.json()) as Record<string, any>;
}

function assertPostScope(user: { role: string; universityId: string | null }, post: any) {
  const universityId = post?.fields?.universityId?.stringValue as string | undefined;
  if (!universityId) return; // global post
  if (user.role === "super_admin" || user.role === "platform_admin") return;
  if (!user.universityId || user.universityId !== universityId) {
    throw Errors.forbidden("Cross-university community access denied");
  }
}

async function runQuery(env: Env, structuredQuery: Record<string, unknown>): Promise<any[]> {
  const res = await privilegedFetch(env, ":runQuery", {
    method: "POST",
    body: JSON.stringify({ structuredQuery }),
  });
  if (!res.ok) return [];
  const rows = (await res.json()) as { document?: any }[];
  return rows.map((r) => r.document).filter(Boolean);
}

function parseDoc(doc: any): Record<string, any> {
  const out: Record<string, any> = { id: doc.name?.split("/").pop() ?? "" };
  for (const [key, value] of Object.entries(doc.fields ?? {})) {
    const v = value as any;
    if ("stringValue" in v) out[key] = v.stringValue;
    else if ("integerValue" in v) out[key] = Number(v.integerValue);
    else if ("booleanValue" in v) out[key] = v.booleanValue;
    else if ("timestampValue" in v) out[key] = v.timestampValue;
    else if ("arrayValue" in v) out[key] = (v.arrayValue.values ?? []).map((x: any) => x.stringValue);
    else if ("nullValue" in v) out[key] = null;
  }
  return out;
}

communityRoutes.get("/feed", async (c) => {
  const user = c.get("user");
  const scope = c.req.query("scope") ?? "university";
  const universityId = c.req.query("universityId") ?? user.universityId ?? undefined;
  assertUniversityScope(user, universityId ?? undefined);
  const limit = Math.min(parseInt(c.req.query("limit") ?? "20", 10) || 20, 50);
  const filters: any[] = [
    { fieldFilter: { field: { fieldPath: "status" }, op: "EQUAL", value: { stringValue: "published" } } },
  ];
  const requestedScope = scope === "global" ? "global" : "university";
  filters.push({ fieldFilter: { field: { fieldPath: "scope" }, op: "EQUAL", value: { stringValue: requestedScope } } });
  const rows = await runQuery(c.env, {
    from: [{ collectionId: "community_posts" }],
    where: { compositeFilter: { op: "AND", filters } },
    orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
    limit,
  });
  const data = rows
    .map(parseDoc)
    .filter((d) => !d.universityId || d.universityId === universityId || user.role === "super_admin" || user.role === "platform_admin");
  return c.json({ data, nextCursor: null });
});

const postSchema = z.object({
  content: z.string().min(1).max(5000),
  scope: z.enum(["university", "global"]).default("university"),
  mediaUrls: z.array(z.string().url()).max(10).optional(),
  hashtags: z.array(z.string()).max(20).optional(),
});

communityRoutes.post("/posts", async (c) => {
  const user = c.get("user");
  const parsed = postSchema.safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid post", parsed.error.flatten());
  if (parsed.data.scope === "university" && !user.universityId) {
    throw Errors.forbidden("No university scope");
  }
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const author = await resolveAuthorIdentity(c.env, user.uid);
  const doc = {
    fields: {
      id: { stringValue: id },
      authorId: { stringValue: user.uid },
      authorDisplayName: { stringValue: author.authorDisplayName },
      authorPhotoUrl: author.authorPhotoUrl
        ? { stringValue: author.authorPhotoUrl }
        : { nullValue: null },
      content: { stringValue: parsed.data.content },
      scope: { stringValue: parsed.data.scope },
      universityId: user.universityId ? { stringValue: user.universityId } : { nullValue: null },
      mediaUrls: { arrayValue: { values: (parsed.data.mediaUrls ?? []).map((u) => ({ stringValue: u })) } },
      hashtags: { arrayValue: { values: (parsed.data.hashtags ?? []).map((h) => ({ stringValue: h })) } },
      likeCount: { integerValue: "0" },
      commentCount: { integerValue: "0" },
      status: { stringValue: "published" },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await privilegedFetch(c.env, `community_posts?documentId=${id}`, {
    method: "POST",
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to create post");
  return c.json({ data: { id } }, 201);
});

/**
 * Reaction documents are one-per-user-per-post. `like` keeps the legacy doc id
 * so existing like toggles and counts remain valid; other reactions get a
 * type-suffixed id so they can coexist with a like.
 */
function reactionDocId(postId: string, uid: string, reaction: string): string {
  return reaction === "like" ? `${postId}_${uid}` : `${postId}_${uid}_${reaction}`;
}

async function setReaction(
  env: Env,
  user: { uid: string },
  postId: string,
  post: Record<string, any>,
  reaction: string,
  active: boolean,
): Promise<{ id: string; active: boolean; likeCount: number }> {
  const id = reactionDocId(postId, user.uid, reaction);
  const path = `community_reactions/${encodeURIComponent(id)}`;
  const current = await privilegedFetch(env, path);
  const currentDoc = current.ok ? ((await current.json().catch(() => null)) as any) : null;
  const now = new Date().toISOString();
  let likeCount = parseInt(post.fields?.likeCount?.integerValue ?? "0", 10) || 0;

  if (!active) {
    if (current.ok) {
      const del = await privilegedFetch(env, path, { method: "DELETE" });
      if (!del.ok) throw Errors.internal("Failed to remove reaction");
      if (reaction === "like") likeCount = Math.max(0, likeCount - 1);
    }
    return { id, active: false, likeCount };
  }

  const fields: Record<string, unknown> = {
    id: { stringValue: id },
    postId: { stringValue: postId },
    userId: { stringValue: user.uid },
    type: { stringValue: reaction },
    reaction: { stringValue: reaction },
    universityId: post.fields?.universityId ?? { nullValue: null },
    createdAt: currentDoc?.fields?.createdAt ?? { timestampValue: now },
    updatedAt: { timestampValue: now },
  };

  if (current.ok) {
    const mask = Object.keys(fields)
      .map((field) => `updateMask.fieldPaths=${field}`)
      .join("&");
    const update = await privilegedFetch(env, `${path}?${mask}`, {
      method: "PATCH",
      body: JSON.stringify({ fields }),
    });
    if (!update.ok) throw Errors.internal("Failed to update reaction");
  } else {
    const create = await privilegedFetch(env, `community_reactions?documentId=${encodeURIComponent(id)}`, {
      method: "POST",
      body: JSON.stringify({ fields }),
    });
    if (!create.ok) throw Errors.internal("Failed to add reaction");
    if (reaction === "like") likeCount += 1;
  }

  if (reaction === "like" && !current.ok) {
    await privilegedFetch(
      env,
      `community_posts/${encodeURIComponent(postId)}?updateMask.fieldPaths=likeCount&updateMask.fieldPaths=updatedAt`,
      {
        method: "PATCH",
        body: JSON.stringify({ fields: { likeCount: { integerValue: String(likeCount) }, updatedAt: { timestampValue: now } } }),
      },
    );
  }
  return { id, active: true, likeCount };
}

/** Toggle a like using the legacy per-user reaction doc so counts stay correct. */
communityRoutes.post("/posts/:id/like", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const post = await getPost(c.env, id);
  assertPostScope(user, post);
  const current = await privilegedFetch(
    c.env,
    `community_reactions/${encodeURIComponent(reactionDocId(id, user.uid, "like"))}`,
  );
  const result = await setReaction(c.env, user, id, post, "like", !current.ok);
  return c.json({ data: { liked: result.active, likeCount: result.likeCount } });
});

const reactionSchema = z.object({
  reaction: z.string().min(1).max(32).regex(/^[a-z0-9_-]+$/),
  active: z.boolean().optional().default(true),
});

/** Generic reactions used by the Student App (heart, fire, ...). */
communityRoutes.post("/posts/:id/reactions", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const post = await getPost(c.env, id);
  assertPostScope(user, post);
  const parsed = reactionSchema.safeParse(await c.req.json().catch(() => null));
  if (!parsed.success) throw Errors.validation("Invalid reaction", parsed.error.flatten());
  const result = await setReaction(
    c.env,
    user,
    id,
    post,
    parsed.data.reaction.toLowerCase(),
    parsed.data.active,
  );
  return c.json({
    data: {
      id: result.id,
      postId: id,
      reaction: parsed.data.reaction.toLowerCase(),
      active: result.active,
      likeCount: result.likeCount,
    },
  });
});

const commentSchema = z.object({
  content: z.string().min(1).max(2000),
  parentId: z.string().max(128).optional(),
});

communityRoutes.get("/posts/:id/comments", async (c) => {
  const user = c.get("user");
  const postId = c.req.param("id");
  const post = await getPost(c.env, postId);
  assertPostScope(user, post);
  const rows = await runQuery(c.env, {
    from: [{ collectionId: "community_comments" }],
    where: {
      compositeFilter: {
        op: "AND",
        filters: [
          { fieldFilter: { field: { fieldPath: "postId" }, op: "EQUAL", value: { stringValue: postId } } },
          { fieldFilter: { field: { fieldPath: "status" }, op: "EQUAL", value: { stringValue: "published" } } },
        ],
      },
    },
    orderBy: [{ field: { fieldPath: "createdAt" }, direction: "ASCENDING" }],
    limit: 200,
  });
  return c.json({ data: rows.map(parseDoc) });
});

communityRoutes.post("/posts/:id/comments", async (c) => {
  const user = c.get("user");
  const postId = c.req.param("id");
  const post = await getPost(c.env, postId);
  assertPostScope(user, post);
  const parsed = commentSchema.safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid comment", parsed.error.flatten());
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const author = await resolveAuthorIdentity(c.env, user.uid);
  const doc = {
    fields: {
      id: { stringValue: id },
      postId: { stringValue: postId },
      authorId: { stringValue: user.uid },
      authorDisplayName: { stringValue: author.authorDisplayName },
      authorPhotoUrl: author.authorPhotoUrl
        ? { stringValue: author.authorPhotoUrl }
        : { nullValue: null },
      universityId: post.fields?.universityId ?? { nullValue: null },
      content: { stringValue: parsed.data.content },
      parentId: parsed.data.parentId ? { stringValue: parsed.data.parentId } : { nullValue: null },
      likeCount: { integerValue: "0" },
      status: { stringValue: "published" },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await privilegedFetch(c.env, `community_comments?documentId=${id}`, {
    method: "POST",
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to comment");
  const count = parseInt(post.fields?.commentCount?.integerValue ?? "0", 10) + 1;
  await privilegedFetch(
    c.env,
    `community_posts/${encodeURIComponent(postId)}?updateMask.fieldPaths=commentCount&updateMask.fieldPaths=updatedAt`,
    {
      method: "PATCH",
      body: JSON.stringify({ fields: { commentCount: { integerValue: String(count) }, updatedAt: { timestampValue: now } } }),
    },
  );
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
      universityId: user.universityId ? { stringValue: user.universityId } : { nullValue: null },
      reason: { stringValue: reason },
      details: details ? { stringValue: details } : { nullValue: null },
      status: { stringValue: "pending" },
      createdAt: { timestampValue: now },
    },
  };
  const res = await privilegedFetch(c.env, `community_reports?documentId=${id}`, {
    method: "POST",
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to report");
  return c.json({ data: { id } }, 201);
});

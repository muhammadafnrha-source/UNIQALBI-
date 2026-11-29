// Expanded admin moderation queues. The Admin Dashboard calls:
//   GET   /admin/moderation/{queue}?status&universityId
//   PATCH /admin/moderation/{queue}/{id}  { status, assignedTo, notes, action, targetId }
//   POST  /admin/uniqsnap/{id}/{hide|restrict|remove}
// All writes use the Worker service account and produce an audit entry.
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import {
  ADMIN_ROLES,
  assertUniversityScope,
  requireAdminRoles,
} from "../middleware/auth";
import {
  auditMutation,
  getDocument,
  listDocuments,
  patchDocument,
} from "../services/firestoreDocs";
import { disableAuthUser } from "../services/adminAuth";

type App = Hono<{ Bindings: Env; Variables: Variables }>;

const QUEUE_COLLECTIONS: Record<string, string> = {
  reports: "community_reports",
  posts: "community_posts",
  comments: "community_comments",
  uniqsnap: "uniqsnap",
  deletions: "deletion_requests",
};

const MODERATION_STATUSES = [
  "pending", "escalated", "flagged", "reported", "actioned",
  "dismissed", "resolved", "hidden", "restricted", "removed",
] as const;

const ACTION_STATUS: Record<string, string> = {
  hide: "hidden",
  restrict: "restricted",
  remove: "removed",
  dismiss: "dismissed",
  resolve: "resolved",
  escalate: "escalated",
  approve: "actioned",
};

const resolveSchema = z.object({
  status: z.enum(MODERATION_STATUSES).optional(),
  action: z.enum(["hide", "restrict", "remove", "dismiss", "resolve", "escalate", "approve"]).optional(),
  assignedTo: z.string().max(128).optional(),
  notes: z.string().max(2000).optional(),
  reviewedAt: z.string().max(64).optional(),
  targetId: z.string().max(128).optional(),
});

const idSchema = z.object({ targetId: z.string().min(1).max(128) });

function queueCollection(queue: string): string {
  const collection = QUEUE_COLLECTIONS[queue];
  if (!collection) throw Errors.notFound("Unknown moderation queue");
  return collection;
}

function normalize(queue: string, doc: Record<string, any>): Record<string, any> {
  const status = typeof doc.status === "string" && doc.status ? doc.status : "pending";
  const targetId = doc.targetId ?? doc.postId ?? doc.commentId ?? doc.snapId ?? doc.id;
  return {
    ...doc,
    id: doc.id ?? targetId,
    queue,
    status,
    targetId,
    targetType: doc.targetType ?? (queue === "uniqsnap" ? "uniqsnap" : queue.replace(/s$/, "")),
    ...(queue === "uniqsnap" ? { snapId: doc.snapId ?? doc.id } : {}),
  };
}

async function listQueue(c: any, queue: string) {
  const collection = queueCollection(queue);
  const status = c.req.query("status");
  const universityId = c.req.query("universityId");
  const user = c.get("user");
  assertUniversityScope(user, universityId ?? undefined);
  const docs = await listDocuments(c.env, `${collection}?pageSize=1000`);
  const data = docs
    .map((doc) => normalize(queue, doc))
    .filter((doc) => !status || doc.status === status)
    .filter((doc) => !universityId || doc.universityId === universityId)
    .filter((doc) => {
      if (user.role === "super_admin" || user.role === "platform_admin") return true;
      return !doc.universityId || doc.universityId === user.universityId;
    });
  return c.json({ data, queue });
}

/** Status changes that should also be reflected on the moderated object. */
function targetPatch(
  queue: string,
  doc: Record<string, any>,
  status: string,
  targetOverride?: string,
  action?: string,
) {
  const targetId = targetOverride ?? doc.targetId ?? doc.postId ?? doc.commentId ?? doc.id;
  if (!targetId) return null;
  if (queue === "deletions") return null; // handled explicitly in resolveModeration
  if (queue === "reports") {
    const type = String(doc.targetType ?? doc.type ?? "post").toLowerCase();
    if (!["post", "comment", "uniqsnap", "snap"].includes(type)) return null;
    const collection = type === "comment" ? "community_comments" : type === "post" ? "community_posts" : "uniqsnap";
    return { collection, targetId: String(targetId), status };
  }
  if (queue === "uniqsnap") {
    return { collection: "uniqsnap", targetId: String(doc.snapId ?? doc.id), status };
  }
  if (action === "hide" || action === "restrict" || action === "remove" ||
      status === "hidden" || status === "restricted" || status === "removed") {
    const collection = queue === "posts" ? "community_posts" : "community_comments";
    return { collection, targetId: String(targetId), status };
  }
  return null;
}

async function resolveModeration(c: any, queue: string, moderationId: string) {
  const collection = queueCollection(queue);
  const raw = await c.req.json().catch(() => ({}));
  const parsed = resolveSchema.safeParse(raw);
  if (!parsed.success) throw Errors.validation("Invalid moderation action", parsed.error.flatten());
  const body = parsed.data;
  const doc = await getDocument(c.env, `${collection}/${encodeURIComponent(moderationId)}`);
  if (!doc) throw Errors.notFound("Moderation item not found");
  assertUniversityScope(c.get("user"), (doc.universityId as string | undefined) ?? null);

  const normalized = normalize(queue, doc);
  const status = body.status ?? (body.action ? ACTION_STATUS[body.action] : undefined);
  const user = c.get("user");
  const now = body.reviewedAt ?? new Date().toISOString();
  const values: Record<string, unknown> = {
    ...(status ? { status } : {}),
    ...(body.assignedTo !== undefined ? { assignedTo: body.assignedTo } : {}),
    ...(body.notes !== undefined ? { notes: body.notes } : {}),
    ...(body.action ? { action: body.action, actionBy: user.uid } : {}),
    reviewedAt: now,
    updatedBy: user.uid,
    updatedAt: new Date().toISOString(),
  };
  await patchDocument(c.env, `${collection}/${encodeURIComponent(moderationId)}`, values);

  // Account deletion requests are a real moderation queue: approving one
  // disables the Firebase Auth user and closes the client profile record.
  if (queue === "deletions" && status && ["actioned", "resolved", "removed"].includes(status)) {
    const uid = String(normalized.targetId ?? normalized.userId ?? "");
    if (!uid) throw Errors.validation("Deletion request has no target user");
    await disableAuthUser(c.env, uid);
    await patchDocument(c.env, `users/${encodeURIComponent(uid)}`, {
      status: "deleted",
      deletionCompletedAt: now,
      deletionRequestId: moderationId,
      updatedBy: user.uid,
      updatedAt: new Date().toISOString(),
    });
  }

  if (status) {
    const patch = targetPatch(queue, normalized, status, body.targetId, body.action);
    if (patch && !(patch.collection === collection && patch.targetId === moderationId)) {
      await patchDocument(c.env, `${patch.collection}/${encodeURIComponent(patch.targetId)}`, {
        status: patch.status,
        updatedBy: user.uid,
        updatedAt: new Date().toISOString(),
      });
    }
  }

  await auditMutation(c.env, user, `moderation.${queue}.resolve`, queue, moderationId, {
    ...(status ? { status } : {}),
    ...(body.action ? { action: body.action } : {}),
    universityId: String(doc.universityId ?? ""),
  });
  return c.json({ data: { ...normalize(queue, { ...doc, ...values }), id: moderationId } });
}

export const adminModerationRoutes: App = new Hono<{ Bindings: Env; Variables: Variables }>();
adminModerationRoutes.use("*", requireAdminRoles(...ADMIN_ROLES));

adminModerationRoutes.get("/", (c) => listQueue(c, c.req.query("queue") ?? "reports"));
adminModerationRoutes.get("/:queue", (c) => listQueue(c, c.req.param("queue")));
adminModerationRoutes.patch("/", async (c) => {
  const raw = await c.req.json().catch(() => ({}));
  const parsed = idSchema.safeParse(raw);
  if (!parsed.success) throw Errors.validation("A targetId is required");
  return resolveModeration(c, c.req.query("queue") ?? "reports", parsed.data.targetId);
});
adminModerationRoutes.patch("/:queue", async (c) => {
  const raw = await c.req.json().catch(() => ({}));
  const parsed = idSchema.safeParse(raw);
  if (!parsed.success) throw Errors.validation("A targetId is required");
  return resolveModeration(c, c.req.param("queue"), parsed.data.targetId);
});
adminModerationRoutes.patch("/:queue/:id", (c) => resolveModeration(c, c.req.param("queue"), c.req.param("id")));
adminModerationRoutes.post("/:queue/:id", (c) => resolveModeration(c, c.req.param("queue"), c.req.param("id")));

/** UniqSnap hide/restrict/remove actions used by the moderation console. */
export const adminUniqSnapActionRoutes: App = new Hono<{ Bindings: Env; Variables: Variables }>();
adminUniqSnapActionRoutes.use("*", requireAdminRoles(...ADMIN_ROLES));

async function snapAction(c: any, id: string, action: "hide" | "restrict" | "remove") {
  const doc = await getDocument(c.env, `uniqsnap/${encodeURIComponent(id)}`);
  if (!doc) throw Errors.notFound("Snap not found");
  assertUniversityScope(c.get("user"), (doc.universityId as string | undefined) ?? null);
  const status = ACTION_STATUS[action]!;
  const user = c.get("user");
  const values = {
    status,
    moderationStatus: status,
    actionBy: user.uid,
    updatedBy: user.uid,
    updatedAt: new Date().toISOString(),
  };
  await patchDocument(c.env, `uniqsnap/${encodeURIComponent(id)}`, values);
  await auditMutation(c.env, user, `uniqsnap.${action}`, "uniqsnap", id, {
    universityId: String(doc.universityId ?? ""),
  });
  return c.json({ data: { ...values, id, action, status } });
}

for (const action of ["hide", "restrict", "remove"] as const) {
  adminUniqSnapActionRoutes.post(`/:id/${action}`, (c) => snapAction(c, c.req.param("id"), action));
}

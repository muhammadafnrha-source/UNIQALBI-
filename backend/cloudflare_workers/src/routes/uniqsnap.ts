// src/routes/uniqsnap.ts
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import { r2Bucket, presignPut, presignGet, deleteObject } from "../security/r2";
import { createDeletionJob, privilegedFetch } from "../services/firestore";

export const uniqsnapRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
const FS = (env: Env) => `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;

/** UniqSnap is campus-only: both parties must be active students at the same university. */
async function assertSameUniversity(env: Env, senderId: string, recipientId: string) {
  if (senderId === recipientId) throw Errors.validation("Cannot send a snap to yourself");
  const [senderRes, recipientRes] = await Promise.all([
    privilegedFetch(env, `users/${encodeURIComponent(senderId)}`),
    privilegedFetch(env, `users/${encodeURIComponent(recipientId)}`),
  ]);
  if (!senderRes.ok || !recipientRes.ok) throw Errors.validation("Recipient not found");
  const sender = (await senderRes.json()) as any;
  const recipient = (await recipientRes.json()) as any;
  const senderUniversity = sender.fields?.universityId?.stringValue;
  const recipientUniversity = recipient.fields?.universityId?.stringValue;
  if (!senderUniversity || !recipientUniversity || senderUniversity !== recipientUniversity) {
    throw Errors.forbidden("Recipient must belong to your university");
  }
  if (recipient.fields?.status?.stringValue === "suspended") {
    throw Errors.forbidden("Recipient is not active");
  }
}

const LIMITS = {
  photoMaxBytes: 5 * 1024 * 1024,
  videoMaxBytes: 25 * 1024 * 1024,
  videoMaxSec: 30,
  dailySendLimit: 50,
  unopenedExpiryHours: 24,
  viewingDurationSec: 10,
};

// Request upload authorization
const uploadAuthSchema = z.object({
  mediaType: z.enum(["photo", "video"]),
  sizeBytes: z.number().int().positive(),
  durationSec: z.number().int().positive().optional(),
  recipientId: z.string(),
  mimeType: z.string(),
});

uniqsnapRoutes.post("/upload-auth", async (c) => {
  const user = c.get("user");
  const body = await c.req.json();
  const parsed = uploadAuthSchema.safeParse(body);
  if (!parsed.success) throw Errors.validation("Invalid request", parsed.error.flatten());
  const d = parsed.data;

  if (d.mediaType === "photo" && d.sizeBytes > LIMITS.photoMaxBytes) throw Errors.validation("Photo too large");
  if (d.mediaType === "video") {
    if (d.sizeBytes > LIMITS.videoMaxBytes) throw Errors.validation("Video too large");
    if ((d.durationSec ?? 0) > LIMITS.videoMaxSec) throw Errors.validation("Video too long");
  }
  const allowedMime = d.mediaType === "photo"
    ? ["image/jpeg", "image/png", "image/webp"]
    : ["video/mp4", "video/webm"];
  if (!allowedMime.includes(d.mimeType)) throw Errors.validation("Unsupported mime type");
  await assertSameUniversity(c.env, user.uid, d.recipientId);

  // Daily send limit: count snaps already sent today by this user.
  const since = new Date(Date.now() - 24 * 3600 * 1000).toISOString();
  const countRes = await fetch(`${FS(c.env)}/:runQuery`, {
    method: "POST",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: "uniqsnap" }],
        where: {
          compositeFilter: {
            op: "AND",
            filters: [
              { fieldFilter: { field: { fieldPath: "senderId" }, op: "EQUAL", value: { stringValue: user.uid } } },
              { fieldFilter: { field: { fieldPath: "createdAt" }, op: "GREATER_THAN_OR_EQUAL", value: { timestampValue: since } } },
            ],
          },
        },
      },
    }),
  });
  if (countRes.ok) {
    const rows = (await countRes.json()) as unknown[];
    if (rows.length >= LIMITS.dailySendLimit) throw Errors.rateLimited("Daily UniqSnap send limit reached");
  }

  const snapId = crypto.randomUUID();
  const ext = d.mediaType === "photo" ? "jpg" : "mp4";
  const key = `uniqsnap/pending/${user.uid}/${snapId}.${ext}`;
  const url = await presignPut(c.env, "ephemeral", key, d.mimeType, 300);

  return c.json({ data: { snapId, uploadUrl: url, key, expiresIn: 300 } });
});

// Create snap metadata after upload
const createSnapSchema = z.object({
  snapId: z.string(),
  key: z.string(),
  recipientId: z.string(),
  mediaType: z.enum(["photo", "video"]),
  sizeBytes: z.number().int().positive(),
  durationSec: z.number().int().optional(),
  thumbnailKey: z.string().optional(),
});

uniqsnapRoutes.post("/", async (c) => {
  const user = c.get("user");
  const body = await c.req.json();
  const parsed = createSnapSchema.safeParse(body);
  if (!parsed.success) throw Errors.validation("Invalid snap", parsed.error.flatten());
  const d = parsed.data;
  await assertSameUniversity(c.env, user.uid, d.recipientId);

  // Verify object exists in R2
  const exists = await r2Bucket(c.env, "ephemeral").head(d.key);
  if (!exists) throw Errors.validation("Uploaded object not found");

  const now = new Date().toISOString();
  const expiresAt = new Date(Date.now() + LIMITS.unopenedExpiryHours * 3600 * 1000).toISOString();
  const doc = {
    fields: {
      id: { stringValue: d.snapId },
      senderId: { stringValue: user.uid },
      recipientId: { stringValue: d.recipientId },
      mediaType: { stringValue: d.mediaType },
      r2Key: { stringValue: d.key },
      thumbnailKey: d.thumbnailKey ? { stringValue: d.thumbnailKey } : { nullValue: null },
      sizeBytes: { integerValue: String(d.sizeBytes) },
      durationSec: d.durationSec ? { integerValue: String(d.durationSec) } : { nullValue: null },
      status: { stringValue: "sent" },
      expiresAt: { timestampValue: expiresAt },
      deletionStatus: { stringValue: "none" },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await fetch(`${FS(c.env)}/uniqsnap?documentId=${d.snapId}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to create snap");

  // Move object from pending to active? Keep key; status tracks. Notify recipient via FCM (omitted; client polls inbox).
  return c.json({ data: { id: d.snapId, status: "sent", expiresAt } }, 201);
});

// Inbox (recipient) - metadata only, no media URL
uniqsnapRoutes.get("/inbox", async (c) => {
  const user = c.get("user");
  const body: any = {
    structuredQuery: {
      from: [{ collectionId: "uniqsnap" }],
      where: { fieldFilter: { field: { fieldPath: "recipientId" }, op: "EQUAL", value: { stringValue: user.uid } } },
      orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
      limit: 50,
    },
  };
  const res = await fetch(`${FS(c.env)}/:runQuery`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  if (!res.ok) return c.json({ data: [] });
  const rows = (await res.json()) as { document?: any }[];
  const docs = (rows.map((r) => r.document).filter(Boolean) as any[]).filter((d) => {
    const st = d.fields?.status?.stringValue;
    return st === "sent" || st === "delivered" || st === "viewing";
  });
  // Strip any r2Key from response? Keep id, sender, mediaType, createdAt, status, expiresAt only
  const safe = docs.map((d) => ({
    id: d.fields?.id?.stringValue,
    senderId: d.fields?.senderId?.stringValue,
    mediaType: d.fields?.mediaType?.stringValue,
    status: d.fields?.status?.stringValue,
    expiresAt: d.fields?.expiresAt?.timestampValue,
    createdAt: d.fields?.createdAt?.timestampValue,
  }));
  return c.json({ data: safe });
});

// Sent snaps (metadata only) - powers recipient picker "recent" list.
uniqsnapRoutes.get("/sent", async (c) => {
  const user = c.get("user");
  const body: any = {
    structuredQuery: {
      from: [{ collectionId: "uniqsnap" }],
      where: { fieldFilter: { field: { fieldPath: "senderId" }, op: "EQUAL", value: { stringValue: user.uid } } },
      orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
      limit: 30,
    },
  };
  const res = await fetch(`${FS(c.env)}/:runQuery`, { method: "POST", headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" }, body: JSON.stringify(body) });
  if (!res.ok) return c.json({ data: [] });
  const rows = (await res.json()) as { document?: any }[];
  const seen = new Set<string>();
  const data = (rows.map((r) => r.document).filter(Boolean) as any[]).flatMap((d) => {
    const recipientId = d.fields?.recipientId?.stringValue as string | undefined;
    if (!recipientId || seen.has(recipientId)) return [];
    seen.add(recipientId);
    return [{ recipientId, displayName: recipientId.substring(0, 8), mediaType: d.fields?.mediaType?.stringValue, createdAt: d.fields?.createdAt?.timestampValue }];
  });
  return c.json({ data });
});

// Open snap (atomic claim) - returns short-lived viewing session + signed GET URL
uniqsnapRoutes.post("/:id/open", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");

  const res = await fetch(`${FS(c.env)}/uniqsnap/${id}`);
  if (!res.ok) throw Errors.notFound("Snap not found");
  const doc = (await res.json()) as any;
  const f = doc.fields;
  if (f.recipientId?.stringValue !== user.uid) throw Errors.forbidden();
  const status = f.status?.stringValue;
  if (status === "viewed" || status === "deleted" || status === "expired") throw Errors.conflict("Snap already viewed or unavailable");
  if (status === "viewing") throw Errors.conflict("Snap is being viewed");
  // Check expiry
  const expiresAt = new Date(f.expiresAt?.timestampValue ?? 0).getTime();
  if (Date.now() > expiresAt) {
    // mark expired
    await fetch(`${FS(c.env)}/uniqsnap/${id}?updateMask.fieldPaths=status&updateMask.fieldPaths=updatedAt`, {
      method: "PATCH",
      headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
      body: JSON.stringify({ fields: { status: { stringValue: "expired" }, updatedAt: { timestampValue: new Date().toISOString() } } }),
    });
    throw Errors.conflict("Snap expired");
  }

  // Atomic claim: PATCH with an updateTime precondition so two concurrent
  // viewers cannot both claim the same snap (last-write-wins is prevented).
  const sessionId = crypto.randomUUID();
  const now = new Date().toISOString();
  const sessionExpires = new Date(Date.now() + LIMITS.viewingDurationSec * 1000).toISOString();
  const updateTime = (doc as any).updateTime as string | undefined;
  const precondition = updateTime ? `&currentDocument.updateTime=${encodeURIComponent(updateTime)}` : "";

  const uRes = await fetch(`${FS(c.env)}/uniqsnap/${id}?updateMask.fieldPaths=status&updateMask.fieldPaths=updatedAt${precondition}`, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { status: { stringValue: "viewing" }, updatedAt: { timestampValue: now } } }),
  });
  if (!uRes.ok) throw Errors.conflict("Snap was claimed by another viewer");

  // Create view session doc
  const sessionDoc = {
    fields: {
      id: { stringValue: sessionId },
      snapId: { stringValue: id },
      recipientId: { stringValue: user.uid },
      startedAt: { timestampValue: now },
      expiresAt: { timestampValue: sessionExpires },
      status: { stringValue: "active" },
      createdAt: { timestampValue: now },
    },
  };
  await fetch(`${FS(c.env)}/snap_view_sessions?documentId=${sessionId}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify(sessionDoc),
  });

  // Issue short-lived signed GET URL
  const key = f.r2Key?.stringValue as string;
  const viewUrl = await presignGet(c.env, "ephemeral", key, LIMITS.viewingDurationSec + 30);

  return c.json({
    data: {
      sessionId,
      mediaType: f.mediaType?.stringValue,
      viewUrl,
      viewingDurationSec: LIMITS.viewingDurationSec,
      sessionExpiresAt: sessionExpires,
    },
  });
});

// Client callback when viewing ends
uniqsnapRoutes.post("/:id/view-end", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const body = await c.req.json();
  const sessionId = body.sessionId as string;

  const res = await fetch(`${FS(c.env)}/uniqsnap/${id}`);
  if (!res.ok) throw Errors.notFound("Snap not found");
  const doc = (await res.json()) as any;
  if (doc.fields?.recipientId?.stringValue !== user.uid) throw Errors.forbidden();

  // Mark viewed
  const now = new Date().toISOString();
  await fetch(`${FS(c.env)}/uniqsnap/${id}?updateMask.fieldPaths=status&updateMask.fieldPaths=viewedAt&updateMask.fieldPaths=updatedAt`, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { status: { stringValue: "viewed" }, viewedAt: { timestampValue: now }, updatedAt: { timestampValue: now } } }),
  });

  // End session
  if (sessionId) {
    await fetch(`${FS(c.env)}/snap_view_sessions/${sessionId}?updateMask.fieldPaths=status&updateMask.fieldPaths=endedAt`, {
      method: "PATCH",
      headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
      body: JSON.stringify({ fields: { status: { stringValue: "ended" }, endedAt: { timestampValue: now } } }),
    });
  }

  // Delete media (async best-effort; also scheduled cleanup)
  const key = doc.fields?.r2Key?.stringValue as string;
  const thumb = doc.fields?.thumbnailKey?.stringValue as string | undefined;
  const deletionJob = async () => {
    try {
      await deleteObject(c.env, "ephemeral", key);
      if (thumb) await deleteObject(c.env, "ephemeral", thumb);
      // Mark deletion status
      await fetch(`${FS(c.env)}/uniqsnap/${id}?updateMask.fieldPaths=deletionStatus&updateMask.fieldPaths=updatedAt`, {
        method: "PATCH",
        headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
        body: JSON.stringify({ fields: { deletionStatus: { stringValue: "deleted" }, updatedAt: { timestampValue: new Date().toISOString() } } }),
      });
    } catch (e) {
      console.error("Deletion failed", e);
      // Rules deny client writes to deletion_jobs — queue via the service account.
      await createDeletionJob(c.env, {
        targetType: "uniqsnap",
        targetId: id,
        targetKey: key,
        reason: "viewed",
        ...(thumb ? { thumbnailKey: thumb } : {}),
      });
    }
  };
  // Run deletion in background (Workers waitUntil not available in route handler easily; use ctx? Hono has executionCtx)
  // We'll await but wrap in try to not block response too long; for production use waitUntil.
  c.executionCtx.waitUntil(deletionJob());

  return c.json({ data: { id, status: "viewed" } });
});

// Report abuse
uniqsnapRoutes.post("/:id/report", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const body = await c.req.json();
  const reason = body.reason as string;
  if (!reason) throw Errors.validation("reason required");
  const repId = crypto.randomUUID();
  const now = new Date().toISOString();
  await fetch(`${FS(c.env)}/community_reports?documentId=${repId}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      fields: {
        id: { stringValue: repId },
        targetType: { stringValue: "uniqsnap" },
        targetId: { stringValue: id },
        reporterId: { stringValue: user.uid },
        reason: { stringValue: reason },
        status: { stringValue: "pending" },
        createdAt: { timestampValue: now },
      },
    }),
  });
  return c.json({ data: { id: repId } }, 201);
});

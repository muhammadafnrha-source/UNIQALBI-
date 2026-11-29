// src/routes/uniqsnap.ts
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import { r2Bucket, presignPut, presignGet, deleteObject } from "../security/r2";
import { parseUploadKey } from "../security/uploadKeys";
import { createDeletionJob, privilegedFetch } from "../services/firestore";

export const uniqsnapRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

/** Firestore reads/writes here use the Worker service account. Client rules
 * deliberately deny unauthenticated reads, so using the viewer's raw token in
 * a REST fetch made /open and /inbox return 404 in deployed browsers. */
async function fsFetch(env: Env, path: string, init: RequestInit = {}): Promise<Response> {
  return privilegedFetch(env, `uniqsnap/${path.replace(/^\//, "")}`, init);
}

async function runSnapQuery(env: Env, structuredQuery: Record<string, unknown>): Promise<any[]> {
  const res = await privilegedFetch(env, ":runQuery", {
    method: "POST",
    body: JSON.stringify({ structuredQuery }),
  });
  if (!res.ok) return [];
  const rows = (await res.json().catch(() => [])) as { document?: any }[];
  return rows.map((r) => r.document).filter(Boolean);
}

async function getSnap(env: Env, id: string): Promise<any> {
  const res = await fsFetch(env, encodeURIComponent(id));
  if (!res.ok) throw Errors.notFound("Snap not found");
  return (await res.json()) as any;
}

async function patchSnap(
  env: Env,
  id: string,
  fields: Record<string, unknown>,
  updateTime?: string,
): Promise<Response> {
  const mask = Object.keys(fields)
    .map((field) => `updateMask.fieldPaths=${field}`)
    .join("&");
  const precondition = updateTime
    ? `&currentDocument.updateTime=${encodeURIComponent(updateTime)}`
    : "";
  return fsFetch(env, `${encodeURIComponent(id)}?${mask}${precondition}`, {
    method: "PATCH",
    body: JSON.stringify({ fields }),
  });
}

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

const EXT_BY_MIME: Record<string, string> = {
  "image/jpeg": "jpg",
  "image/png": "png",
  "image/webp": "webp",
  "video/mp4": "mp4",
  "video/webm": "webm",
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
  const sent = await runSnapQuery(c.env, {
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
  });
  if (sent.length >= LIMITS.dailySendLimit) throw Errors.rateLimited("Daily UniqSnap send limit reached");

  const snapId = crypto.randomUUID();
  const extension = EXT_BY_MIME[d.mimeType];
  // uploadKeys.ts validates `uniqsnap/{uid}/{uuid}.{ext}` and derives the
  // ephemeral bucket from that prefix. The old pending/ prefix was rejected.
  const key = `uniqsnap/${user.uid}/${snapId}.${extension}`;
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

  const keyInfo = parseUploadKey(d.key);
  if (!keyInfo || keyInfo.bucket !== "ephemeral" || keyInfo.uid !== user.uid) {
    throw Errors.validation("Invalid snap media key");
  }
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
  const res = await privilegedFetch(c.env, `uniqsnap?documentId=${encodeURIComponent(d.snapId)}`, {
    method: "POST",
    body: JSON.stringify({ fields: doc.fields }),
  });
  if (!res.ok) throw Errors.internal("Failed to create snap");

  return c.json({ data: { id: d.snapId, status: "sent", expiresAt } }, 201);
});

// Inbox (recipient) - metadata only, no media URL
uniqsnapRoutes.get("/inbox", async (c) => {
  const user = c.get("user");
  const rows = await runSnapQuery(c.env, {
    from: [{ collectionId: "uniqsnap" }],
    where: { fieldFilter: { field: { fieldPath: "recipientId" }, op: "EQUAL", value: { stringValue: user.uid } } },
    orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
    limit: 50,
  });
  const docs = rows.filter((d) => {
    const status = d.fields?.status?.stringValue;
    return status === "sent" || status === "delivered" || status === "viewing";
  });
  const safe = docs.map((d) => ({
    id: d.fields?.id?.stringValue ?? d.name?.split("/").pop(),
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
  const rows = await runSnapQuery(c.env, {
    from: [{ collectionId: "uniqsnap" }],
    where: { fieldFilter: { field: { fieldPath: "senderId" }, op: "EQUAL", value: { stringValue: user.uid } } },
    orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
    limit: 30,
  });
  const seen = new Set<string>();
  const data = rows.flatMap((d) => {
    const recipientId = d.fields?.recipientId?.stringValue as string | undefined;
    if (!recipientId || seen.has(recipientId)) return [];
    seen.add(recipientId);
    return [{
      recipientId,
      displayName: recipientId.substring(0, 8),
      mediaType: d.fields?.mediaType?.stringValue,
      createdAt: d.fields?.createdAt?.timestampValue,
    }];
  });
  return c.json({ data });
});

// Open snap (atomic claim) - returns short-lived viewing session + signed GET URL
uniqsnapRoutes.post("/:id/open", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");

  const doc = await getSnap(c.env, id);
  const f = doc.fields ?? {};
  if (f.recipientId?.stringValue !== user.uid) throw Errors.forbidden();
  const status = f.status?.stringValue;
  if (status === "viewed" || status === "deleted" || status === "expired") {
    throw Errors.conflict("Snap already viewed or unavailable");
  }
  if (status === "viewing") throw Errors.conflict("Snap is being viewed");
  const expiresAt = new Date(f.expiresAt?.timestampValue ?? 0).getTime();
  if (Date.now() > expiresAt || !expiresAt) {
    await patchSnap(c.env, id, {
      status: { stringValue: "expired" },
      updatedAt: { timestampValue: new Date().toISOString() },
    });
    throw Errors.conflict("Snap expired");
  }

  // Atomic claim: Firestore updateTime precondition prevents two concurrent
  // viewers from both claiming a one-time snap.
  const sessionId = crypto.randomUUID();
  const now = new Date().toISOString();
  const sessionExpires = new Date(Date.now() + LIMITS.viewingDurationSec * 1000).toISOString();
  const uRes = await patchSnap(c.env, id, {
    status: { stringValue: "viewing" },
    updatedAt: { timestampValue: now },
  }, doc.updateTime as string | undefined);
  if (!uRes.ok) throw Errors.conflict("Snap was claimed by another viewer");

  // `userId` is required by snap_view_sessions rules; recipientId stays for
  // existing Firestore listeners and moderation tooling.
  const sessionDoc = {
    id: { stringValue: sessionId },
    snapId: { stringValue: id },
    userId: { stringValue: user.uid },
    recipientId: { stringValue: user.uid },
    startedAt: { timestampValue: now },
    expiresAt: { timestampValue: sessionExpires },
    status: { stringValue: "active" },
    createdAt: { timestampValue: now },
  };
  const sessionRes = await privilegedFetch(c.env, `snap_view_sessions?documentId=${encodeURIComponent(sessionId)}`, {
    method: "POST",
    body: JSON.stringify({ fields: sessionDoc }),
  });
  if (!sessionRes.ok) throw Errors.internal("Could not start viewing session");

  const key = f.r2Key?.stringValue as string | undefined;
  if (!key) throw Errors.validation("Snap media is unavailable");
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
  const body = await c.req.json().catch(() => ({}));
  const sessionId = typeof body?.sessionId === "string" ? body.sessionId : "";

  const doc = await getSnap(c.env, id);
  if (doc.fields?.recipientId?.stringValue !== user.uid) throw Errors.forbidden();

  const now = new Date().toISOString();
  await patchSnap(c.env, id, {
    status: { stringValue: "viewed" },
    viewedAt: { timestampValue: now },
    updatedAt: { timestampValue: now },
  });

  if (sessionId) {
    await privilegedFetch(
      c.env,
      `snap_view_sessions/${encodeURIComponent(sessionId)}?updateMask.fieldPaths=status&updateMask.fieldPaths=endedAt`,
      {
        method: "PATCH",
        body: JSON.stringify({
          fields: { status: { stringValue: "ended" }, endedAt: { timestampValue: now } },
        }),
      },
    );
  }

  // Deletion is required for a true one-time view. Run it to completion in the
  // background, with a durable deletion job as the retry path.
  const key = doc.fields?.r2Key?.stringValue as string | undefined;
  const thumb = doc.fields?.thumbnailKey?.stringValue as string | undefined;
  const deletionJob = async () => {
    try {
      if (!key) throw new Error("Snap has no media key");
      await deleteObject(c.env, "ephemeral", key);
      if (thumb) await deleteObject(c.env, "ephemeral", thumb);
      await patchSnap(c.env, id, {
        deletionStatus: { stringValue: "deleted" },
        updatedAt: { timestampValue: new Date().toISOString() },
      });
    } catch (e) {
      console.error("Deletion failed", e);
      await createDeletionJob(c.env, {
        targetType: "uniqsnap",
        targetId: id,
        targetKey: key ?? "",
        reason: "viewed",
        ...(thumb ? { thumbnailKey: thumb } : {}),
      });
    }
  };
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
  const res = await privilegedFetch(c.env, `community_reports?documentId=${encodeURIComponent(repId)}`, {
    method: "POST",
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
  if (!res.ok) throw Errors.internal("Failed to submit report");
  return c.json({ data: { id: repId } }, 201);
});

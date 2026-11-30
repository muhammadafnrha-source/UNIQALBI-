// src/routes/uniqsnap.ts
// University-scoped, windowed Stories-style snaps. Media stays in R2 until the
// 24h expiry sweep; "view once" is enforced per viewer, not globally.
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables, AuthedUser } from "../types";
import { Errors } from "../types";
import { r2Bucket, presignPut, presignGet } from "../security/r2";
import { parseUploadKey } from "../security/uploadKeys";
import { privilegedFetch } from "../services/firestore";
import { createDocumentIfAbsent } from "../services/firestoreDocs";
import {
  UNIQSNAP_WINDOW_LIMIT,
  getUniqSnapTimezone,
  resolveUniqSnapWindow,
} from "../services/uniqsnapWindows";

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

const LIMITS = {
  photoMaxBytes: 5 * 1024 * 1024,
  videoMaxBytes: 25 * 1024 * 1024,
  videoMaxSec: 30,
  expiryHours: 24,
  viewingDurationSec: 10,
};

const EXT_BY_MIME: Record<string, string> = {
  "image/jpeg": "jpg",
  "image/png": "png",
  "image/webp": "webp",
  "video/mp4": "mp4",
  "video/webm": "webm",
};

interface SenderProfile {
  displayName: string;
  universityId: string | null;
  photoUrl?: string;
}

async function getSenderProfile(env: Env, uid: string, email?: string | null): Promise<SenderProfile> {
  const res = await privilegedFetch(env, `users/${encodeURIComponent(uid)}`);
  const f = res.ok ? (((await res.json()) as any).fields ?? {}) : {};
  const photoUrl = f.photoUrl?.stringValue ?? f.profileImageUrl?.stringValue;
  return {
    displayName: f.displayName?.stringValue ?? f.name?.stringValue ?? email ?? uid,
    universityId: f.universityId?.stringValue ?? null,
    ...(typeof photoUrl === "string" && photoUrl ? { photoUrl } : {}),
  };
}

async function requireUniversityId(env: Env, user: AuthedUser): Promise<string> {
  if (user.universityId) return user.universityId;
  const profile = await getSenderProfile(env, user.uid, user.email);
  if (!profile.universityId) throw Errors.forbidden("University not found for your account");
  return profile.universityId;
}

// ---------------------------------------------------------------------------
// Per-user-per-window quota. The counter doc is authoritative; a snap query is
// also used so snaps created before counters existed still count toward 3.
// ---------------------------------------------------------------------------

function counterId(uid: string, windowDate: string, windowKey: string): string {
  return `${uid}_${windowDate}_${windowKey}`;
}

interface WindowCounter {
  exists: boolean;
  count: number;
  updateTime?: string;
}

async function readWindowCounter(
  env: Env,
  uid: string,
  windowDate: string,
  windowKey: string,
): Promise<WindowCounter> {
  const res = await privilegedFetch(
    env,
    `uniqsnap_window_counts/${encodeURIComponent(counterId(uid, windowDate, windowKey))}`,
  );
  if (!res.ok) return { exists: false, count: 0 };
  const doc = (await res.json()) as any;
  const raw = Number(doc.fields?.count?.integerValue ?? doc.fields?.count?.doubleValue ?? 0);
  return {
    exists: true,
    count: Number.isFinite(raw) ? Math.max(0, raw) : 0,
    ...(typeof doc.updateTime === "string" ? { updateTime: doc.updateTime } : {}),
  };
}

async function countWindowSnaps(
  env: Env,
  uid: string,
  windowDate: string,
  windowKey: string,
): Promise<number> {
  const rows = await runSnapQuery(env, {
    from: [{ collectionId: "uniqsnap" }],
    where: {
      compositeFilter: {
        op: "AND",
        filters: [
          { fieldFilter: { field: { fieldPath: "senderId" }, op: "EQUAL", value: { stringValue: uid } } },
          { fieldFilter: { field: { fieldPath: "windowDate" }, op: "EQUAL", value: { stringValue: windowDate } } },
          { fieldFilter: { field: { fieldPath: "windowKey" }, op: "EQUAL", value: { stringValue: windowKey } } },
        ],
      },
    },
    limit: 100,
  });
  return rows.filter((d) => {
    const f = d.fields ?? {};
    return f.senderId?.stringValue === uid
      && f.windowDate?.stringValue === windowDate
      && f.windowKey?.stringValue === windowKey;
  }).length;
}

async function getWindowRemaining(
  env: Env,
  uid: string,
  windowDate: string,
  windowKey: string,
): Promise<number> {
  const [counter, snaps] = await Promise.all([
    readWindowCounter(env, uid, windowDate, windowKey),
    countWindowSnaps(env, uid, windowDate, windowKey),
  ]);
  return Math.max(0, UNIQSNAP_WINDOW_LIMIT - Math.max(counter.count, snaps));
}

/** Optimistically claim one slot in the window. Returns false when full. */
async function claimWindowSlot(
  env: Env,
  uid: string,
  windowDate: string,
  windowKey: string,
): Promise<boolean> {
  const id = counterId(uid, windowDate, windowKey);
  for (let attempt = 0; attempt < 5; attempt += 1) {
    const current = await readWindowCounter(env, uid, windowDate, windowKey);
    const now = new Date().toISOString();
    if (!current.exists) {
      const created = await createDocumentIfAbsent(env, "uniqsnap_window_counts", id, {
        id,
        userId: uid,
        windowDate,
        windowKey,
        count: 1,
        createdAt: now,
        updatedAt: now,
      });
      if (created) return true;
      // Another request created it first; re-read and try to increment.
      continue;
    }
    if (current.count >= UNIQSNAP_WINDOW_LIMIT) return false;

    const precondition = current.updateTime
      ? `&currentDocument.updateTime=${encodeURIComponent(current.updateTime)}`
      : "";
    const res = await privilegedFetch(
      env,
      `uniqsnap_window_counts/${encodeURIComponent(id)}?updateMask.fieldPaths=count&updateMask.fieldPaths=updatedAt${precondition}`,
      {
        method: "PATCH",
        body: JSON.stringify({
          fields: {
            count: { integerValue: String(current.count + 1) },
            updatedAt: { timestampValue: now },
          },
        }),
      },
    );
    if (res.ok) return true;
    if (res.status === 400 || res.status === 409 || res.status === 429) continue;
    throw Errors.internal("Failed to update UniqSnap window quota");
  }
  throw Errors.conflict("UniqSnap window quota is busy, please retry");
}

async function releaseWindowSlot(
  env: Env,
  uid: string,
  windowDate: string,
  windowKey: string,
): Promise<void> {
  try {
    const id = counterId(uid, windowDate, windowKey);
    const current = await readWindowCounter(env, uid, windowDate, windowKey);
    if (!current.exists) return;
    await privilegedFetch(
      env,
      `uniqsnap_window_counts/${encodeURIComponent(id)}?updateMask.fieldPaths=count&updateMask.fieldPaths=updatedAt`,
      {
        method: "PATCH",
        body: JSON.stringify({
          fields: {
            count: { integerValue: String(Math.max(0, current.count - 1)) },
            updatedAt: { timestampValue: new Date().toISOString() },
          },
        }),
      },
    );
  } catch {
    // Best effort: the authoritative claim already happened.
  }
}

// ---------------------------------------------------------------------------
// Window status
// ---------------------------------------------------------------------------

uniqsnapRoutes.get("/window-status", async (c) => {
  const user = c.get("user");
  const timezone = getUniqSnapTimezone(c.env);
  const window = resolveUniqSnapWindow(new Date(), timezone);
  const remaining = await getWindowRemaining(
    c.env,
    user.uid,
    window.windowDate,
    window.key,
  );
  return c.json({
    data: {
      key: window.key,
      label: window.label,
      windowDate: window.windowDate,
      remaining,
      limit: UNIQSNAP_WINDOW_LIMIT,
      serverNow: window.serverNow,
      timezone: window.timezone,
    },
  });
});

// Request upload authorization. No recipient: snaps are posted to the university.
const uploadAuthSchema = z.object({
  mediaType: z.enum(["photo", "video"]),
  sizeBytes: z.number().int().positive(),
  durationSec: z.number().int().positive().optional(),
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
  await requireUniversityId(c.env, user);

  const timezone = getUniqSnapTimezone(c.env);
  const window = resolveUniqSnapWindow(new Date(), timezone);
  const remaining = await getWindowRemaining(c.env, user.uid, window.windowDate, window.key);
  if (remaining <= 0) throw Errors.rateLimited("UniqSnap window limit reached (3 per window)");

  const snapId = crypto.randomUUID();
  const extension = EXT_BY_MIME[d.mimeType]!;
  // uploadKeys.ts validates `uniqsnap/{uid}/{uuid}.{ext}` and derives the
  // ephemeral bucket from that prefix. The old pending/ prefix was rejected.
  const key = `uniqsnap/${user.uid}/${snapId}.${extension}`;
  const url = await presignPut(c.env, "ephemeral", key, d.mimeType, 300);
  const expiresAt = new Date(Date.now() + LIMITS.expiryHours * 3600 * 1000).toISOString();

  return c.json({
    data: {
      snapId,
      uploadUrl: url,
      key,
      expiresIn: 300,
      windowKey: window.key,
      windowDate: window.windowDate,
      expiresAt,
    },
  });
});

// Create snap metadata after upload
const createSnapSchema = z.object({
  snapId: z.string(),
  key: z.string(),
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

  const keyInfo = parseUploadKey(d.key);
  if (!keyInfo || keyInfo.bucket !== "ephemeral" || keyInfo.uid !== user.uid) {
    throw Errors.validation("Invalid snap media key");
  }
  const exists = await r2Bucket(c.env, "ephemeral").head(d.key);
  if (!exists) throw Errors.validation("Uploaded object not found");

  const universityId = await requireUniversityId(c.env, user);
  const profile = await getSenderProfile(c.env, user.uid, user.email);
  const timezone = getUniqSnapTimezone(c.env);
  const window = resolveUniqSnapWindow(new Date(), timezone);
  const claimed = await claimWindowSlot(c.env, user.uid, window.windowDate, window.key);
  if (!claimed) throw Errors.rateLimited("UniqSnap window limit reached (3 per window)");

  const createdAtDate = new Date();
  const now = createdAtDate.toISOString();
  const expiresAt = new Date(
    createdAtDate.getTime() + LIMITS.expiryHours * 3600 * 1000,
  ).toISOString();
  const doc = {
    fields: {
      id: { stringValue: d.snapId },
      senderId: { stringValue: user.uid },
      universityId: { stringValue: universityId },
      senderDisplayName: { stringValue: profile.displayName },
      ...(profile.photoUrl ? { senderPhotoUrl: { stringValue: profile.photoUrl } } : {}),
      audience: { stringValue: "university" },
      mediaType: { stringValue: d.mediaType },
      r2Key: { stringValue: d.key },
      ...(d.thumbnailKey ? { thumbnailKey: { stringValue: d.thumbnailKey } } : {}),
      sizeBytes: { integerValue: String(d.sizeBytes) },
      ...(d.durationSec ? { durationSec: { integerValue: String(d.durationSec) } } : {}),
      status: { stringValue: "active" },
      windowKey: { stringValue: window.key },
      windowDate: { stringValue: window.windowDate },
      windowStartAt: { timestampValue: window.windowStartAt },
      windowEndAt: { timestampValue: window.windowEndAt },
      expiresAt: { timestampValue: expiresAt },
      deletionStatus: { stringValue: "none" },
      viewCount: { integerValue: "0" },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await privilegedFetch(c.env, `uniqsnap?documentId=${encodeURIComponent(d.snapId)}`, {
    method: "POST",
    body: JSON.stringify({ fields: doc.fields }),
  });
  if (!res.ok) {
    await releaseWindowSlot(c.env, user.uid, window.windowDate, window.key);
    throw res.status === 409
      ? Errors.conflict("Snap already exists")
      : Errors.internal("Failed to create snap");
  }

  return c.json({
    data: {
      id: d.snapId,
      status: "active",
      expiresAt,
      windowKey: window.key,
      windowDate: window.windowDate,
    },
  }, 201);
});

// ---------------------------------------------------------------------------
// Feeds. Metadata only: r2Key and signed URLs never leave the Worker here.
// ---------------------------------------------------------------------------

interface FeedItem {
  id: string;
  senderId: string;
  senderDisplayName: string;
  senderPhotoUrl?: string;
  mediaType: string;
  status: string;
  createdAt: string;
  expiresAt: string;
  windowKey: string;
  windowDate: string;
  viewedByMe: boolean;
  isOwn: boolean;
}

function isLiveSnap(d: any, now: number): boolean {
  const f = d?.fields ?? {};
  if (f.status?.stringValue !== "active") return false;
  if (f.deletionStatus?.stringValue === "deleted") return false;
  const expiresAt = new Date(f.expiresAt?.timestampValue ?? 0).getTime();
  return Boolean(expiresAt) && now < expiresAt;
}

function toFeedItem(d: any, uid: string, viewedByMe: boolean): FeedItem {
  const f = d.fields ?? {};
  const senderId = String(f.senderId?.stringValue ?? "");
  const isOwn = senderId === uid;
  const photoUrl = f.senderPhotoUrl?.stringValue;
  return {
    id: String(f.id?.stringValue ?? d.name?.split("/").pop() ?? ""),
    senderId,
    senderDisplayName: String(f.senderDisplayName?.stringValue ?? senderId),
    ...(typeof photoUrl === "string" && photoUrl ? { senderPhotoUrl: photoUrl } : {}),
    mediaType: String(f.mediaType?.stringValue ?? "photo"),
    status: String(f.status?.stringValue ?? "active"),
    createdAt: String(f.createdAt?.timestampValue ?? ""),
    expiresAt: String(f.expiresAt?.timestampValue ?? ""),
    windowKey: String(f.windowKey?.stringValue ?? ""),
    windowDate: String(f.windowDate?.stringValue ?? ""),
    viewedByMe: isOwn ? true : viewedByMe,
    isOwn,
  };
}

async function listFeed(
  env: Env,
  universityId: string,
  uid: string,
  options: { ownOnly?: boolean } = {},
): Promise<FeedItem[]> {
  const now = Date.now();
  const rows = options.ownOnly
    ? await runSnapQuery(env, {
        from: [{ collectionId: "uniqsnap" }],
        where: {
          fieldFilter: { field: { fieldPath: "senderId" }, op: "EQUAL", value: { stringValue: uid } },
        },
        orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
        limit: 50,
      })
    : await runSnapQuery(env, {
        from: [{ collectionId: "uniqsnap" }],
        where: {
          compositeFilter: {
            op: "AND",
            filters: [
              { fieldFilter: { field: { fieldPath: "universityId" }, op: "EQUAL", value: { stringValue: universityId } } },
              { fieldFilter: { field: { fieldPath: "status" }, op: "EQUAL", value: { stringValue: "active" } } },
            ],
          },
        },
        orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
        limit: 100,
      });

  const docs = rows.filter((d) => {
    if (!isLiveSnap(d, now)) return false;
    if (options.ownOnly && d.fields?.senderId?.stringValue !== uid) return false;
    if (!options.ownOnly && d.fields?.universityId?.stringValue !== universityId) return false;
    return true;
  });

  // Batch-read deterministic per-viewer view docs. A failed read is treated as
  // "not viewed" so one bad doc cannot hide the rest of the feed.
  const viewFlags = await Promise.all(docs.map(async (d) => {
    const snapId = String(d.fields?.id?.stringValue ?? d.name?.split("/").pop() ?? "");
    if (!snapId || d.fields?.senderId?.stringValue === uid) return false;
    const res = await privilegedFetch(
      env,
      `uniqsnap_views/${encodeURIComponent(`${snapId}_${uid}`)}`,
    ).catch(() => null);
    return Boolean(res?.ok);
  }));

  return docs.map((d, index) => toFeedItem(d, uid, viewFlags[index] ?? false));
}

async function feedHandler(c: any): Promise<Response> {
  const user = c.get("user") as AuthedUser;
  const universityId = user.universityId
    ?? (await getSenderProfile(c.env, user.uid, user.email)).universityId;
  if (!universityId) return c.json({ data: [] });
  return c.json({ data: await listFeed(c.env, universityId, user.uid) });
}

uniqsnapRoutes.get("/feed", feedHandler);
// Compatibility alias: older clients still call /inbox for the snap feed.
uniqsnapRoutes.get("/inbox", feedHandler);

// Sent metadata is kept for history only; it no longer powers recipient picking.
uniqsnapRoutes.get("/sent", async (c) => {
  const user = c.get("user");
  const universityId = user.universityId
    ?? (await getSenderProfile(c.env, user.uid, user.email)).universityId;
  if (!universityId) return c.json({ data: [] });
  return c.json({ data: await listFeed(c.env, universityId, user.uid, { ownOnly: true }) });
});

// Open snap (per-user one-time claim) - short-lived viewing session + signed GET URL
uniqsnapRoutes.post("/:id/open", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const doc = await getSnap(c.env, id);
  const f = doc.fields ?? {};
  const universityId = await requireUniversityId(c.env, user);
  if (f.universityId?.stringValue !== universityId) throw Errors.forbidden();
  if (f.status?.stringValue !== "active") throw Errors.conflict("Snap is not available");
  const expiresAt = new Date(f.expiresAt?.timestampValue ?? 0).getTime();
  if (!expiresAt || Date.now() >= expiresAt) throw Errors.conflict("Snap expired");
  const key = f.r2Key?.stringValue as string | undefined;
  if (!key) throw Errors.validation("Snap media is unavailable");

  const viewId = `${id}_${user.uid}`;
  const existing = await privilegedFetch(
    c.env,
    `uniqsnap_views/${encodeURIComponent(viewId)}`,
  );
  if (existing.ok) throw Errors.conflict("Already viewed");

  const sessionId = crypto.randomUUID();
  const now = new Date().toISOString();
  const sessionExpires = new Date(Date.now() + LIMITS.viewingDurationSec * 1000).toISOString();
  const senderId = String(f.senderId?.stringValue ?? "");

  // Creating the deterministic view doc with a documentId is the atomic claim:
  // a concurrent second open receives ALREADY_EXISTS and must not get a URL.
  const claim = await privilegedFetch(
    c.env,
    `uniqsnap_views?documentId=${encodeURIComponent(viewId)}`,
    {
      method: "POST",
      body: JSON.stringify({
        fields: {
          id: { stringValue: viewId },
          snapId: { stringValue: id },
          viewerId: { stringValue: user.uid },
          senderId: { stringValue: senderId },
          universityId: { stringValue: universityId },
          viewedAt: { timestampValue: now },
          sessionId: { stringValue: sessionId },
          createdAt: { timestampValue: now },
        },
      }),
    },
  );
  if (claim.status === 409) throw Errors.conflict("Already viewed");
  if (!claim.ok) throw Errors.internal("Could not claim snap view");

  // `userId` is required by snap_view_sessions rules; recipientId stays for
  // existing Firestore listeners and moderation tooling.
  const sessionRes = await privilegedFetch(
    c.env,
    `snap_view_sessions?documentId=${encodeURIComponent(sessionId)}`,
    {
      method: "POST",
      body: JSON.stringify({
        fields: {
          id: { stringValue: sessionId },
          snapId: { stringValue: id },
          userId: { stringValue: user.uid },
          recipientId: { stringValue: user.uid },
          senderId: { stringValue: senderId },
          universityId: { stringValue: universityId },
          startedAt: { timestampValue: now },
          expiresAt: { timestampValue: sessionExpires },
          status: { stringValue: "active" },
          createdAt: { timestampValue: now },
        },
      }),
    },
  );
  if (!sessionRes.ok) {
    await privilegedFetch(c.env, `uniqsnap_views/${encodeURIComponent(viewId)}`, {
      method: "DELETE",
    }).catch(() => undefined);
    throw Errors.internal("Could not start viewing session");
  }

  const viewCount = Number(f.viewCount?.integerValue ?? 0) || 0;
  await patchSnap(
    c.env,
    id,
    {
      viewCount: { integerValue: String(viewCount + 1) },
      updatedAt: { timestampValue: now },
    },
    doc.updateTime as string | undefined,
  ).catch(() => undefined);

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

// Client callback when viewing ends. Media is NOT deleted and the snap stays
// active for everyone else in the university.
uniqsnapRoutes.post("/:id/view-end", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const body = await c.req.json().catch(() => ({}));
  const sessionId = typeof body?.sessionId === "string" ? body.sessionId : "";
  if (!sessionId) throw Errors.validation("sessionId required");

  const sessionRes = await privilegedFetch(
    c.env,
    `snap_view_sessions/${encodeURIComponent(sessionId)}`,
  );
  if (!sessionRes.ok) throw Errors.notFound("Viewing session not found");
  const session = (await sessionRes.json()) as any;
  const f = session.fields ?? {};
  if (f.userId?.stringValue !== user.uid || f.snapId?.stringValue !== id) {
    throw Errors.forbidden();
  }

  if (f.status?.stringValue !== "ended") {
    const now = new Date().toISOString();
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

  return c.json({ data: { id, status: "active" } });
});

// Report abuse (same-university only)
uniqsnapRoutes.post("/:id/report", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const body = await c.req.json();
  const reason = body.reason as string;
  if (!reason) throw Errors.validation("reason required");
  const snap = await getSnap(c.env, id);
  const universityId = await requireUniversityId(c.env, user);
  if (snap.fields?.universityId?.stringValue !== universityId) throw Errors.forbidden();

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
        universityId: { stringValue: universityId },
        reason: { stringValue: reason },
        status: { stringValue: "pending" },
        createdAt: { timestampValue: now },
      },
    }),
  });
  if (!res.ok) throw Errors.internal("Failed to submit report");
  return c.json({ data: { id: repId } }, 201);
});

// src/routes/notifications.ts
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import { sendFcm, sendFcmToUser } from "../services/fcm";
import { privilegedFetch, writeAudit } from "../services/firestore";

export const notificationRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
const FS = (env: Env) => `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;

const NOTIFICATION_ADMIN_ROLES = [
  "super_admin", "platform_admin", "university_admin", "operations_manager", "customer_support_agent",
];

function fromValue(value: any): unknown {
  if (!value || typeof value !== "object") return null;
  if ("stringValue" in value) return value.stringValue;
  if ("integerValue" in value) return Number(value.integerValue);
  if ("doubleValue" in value) return Number(value.doubleValue);
  if ("booleanValue" in value) return value.booleanValue;
  if ("timestampValue" in value) return value.timestampValue;
  if ("nullValue" in value) return null;
  if ("arrayValue" in value) return ((value.arrayValue?.values ?? []) as any[]).map(fromValue);
  if ("mapValue" in value) {
    return Object.fromEntries(
      Object.entries(value.mapValue?.fields ?? {}).map(([k, v]) => [k, fromValue(v)]),
    );
  }
  return null;
}

function parseDoc(doc: any): Record<string, unknown> {
  const out: Record<string, unknown> = { id: doc.name?.split("/").pop() };
  for (const [key, value] of Object.entries(doc.fields ?? {})) out[key] = fromValue(value);
  return out;
}

async function runQuery(env: Env, structuredQuery: Record<string, unknown>): Promise<any[]> {
  const res = await privilegedFetch(env, ":runQuery", {
    method: "POST",
    body: JSON.stringify({ structuredQuery }),
  });
  if (!res.ok) return [];
  const rows = (await res.json().catch(() => [])) as { document?: any }[];
  return rows.map((r) => r.document).filter(Boolean);
}

function createdAtMillis(doc: any): number {
  const raw = doc?.fields?.createdAt?.timestampValue ?? doc?.createdAt;
  const parsed = Date.parse(String(raw ?? ""));
  return Number.isFinite(parsed) ? parsed : 0;
}

function newestFirst(docs: any[]): any[] {
  return [...docs].sort((a, b) => createdAtMillis(b) - createdAtMillis(a));
}

// Legacy broadcasts were written once without a userId. Only these unowned
// notification types are eligible for per-user migration; targeted docs stay
// private to their owner.
const LEGACY_BROADCAST_TYPES = new Set(["broadcast", "announcement", "alert", "system", "message"]);

function isLegacyBroadcast(doc: any): boolean {
  const fields = doc?.fields ?? {};
  const owner = fields.userId?.stringValue;
  if (typeof owner === "string" && owner.trim()) return false;
  const type = String(fields.type?.stringValue ?? "system").toLowerCase();
  return LEGACY_BROADCAST_TYPES.has(type);
}

/** Copy an unowned legacy broadcast into the caller's inbox exactly once. */
async function materializeLegacyBroadcast(
  env: Env,
  uid: string,
  doc: any,
): Promise<Response | null> {
  const sourceId = doc?.name?.split("/").pop();
  if (!sourceId) return null;
  const copyId = `${uid}_${sourceId}`;
  const copyPath = `notifications/${encodeURIComponent(copyId)}`;
  const existing = await privilegedFetch(env, copyPath);
  if (existing.ok) return existing;

  const now = new Date().toISOString();
  const fields: Record<string, unknown> = { ...(doc.fields ?? {}) };
  fields.id = { stringValue: copyId };
  fields.userId = { stringValue: uid };
  fields.sourceNotificationId = { stringValue: sourceId };
  fields.read = fields.read ?? { booleanValue: false };
  fields.createdAt = fields.createdAt ?? { timestampValue: now };
  fields.updatedAt = { timestampValue: now };
  const created = await privilegedFetch(env, `notifications?documentId=${encodeURIComponent(copyId)}`, {
    method: "POST",
    body: JSON.stringify({ fields }),
  });
  if (!created.ok) return null;
  return privilegedFetch(env, copyPath);
}

type NotificationPreferences = {
  messages: boolean;
  orders: boolean;
  community: boolean;
  system: boolean;
};

const DEFAULT_PREFERENCES: NotificationPreferences = {
  messages: true,
  orders: true,
  community: true,
  system: true,
};

const preferenceSchema = z.object({
  messages: z.boolean().optional(),
  orders: z.boolean().optional(),
  community: z.boolean().optional(),
  system: z.boolean().optional(),
}).strict();

function parsePreferences(fields: any): NotificationPreferences {
  return {
    messages: fields?.messages?.booleanValue ?? DEFAULT_PREFERENCES.messages,
    orders: fields?.orders?.booleanValue ?? DEFAULT_PREFERENCES.orders,
    community: fields?.community?.booleanValue ?? DEFAULT_PREFERENCES.community,
    system: fields?.system?.booleanValue ?? DEFAULT_PREFERENCES.system,
  };
}

async function readPreferences(env: Env, uid: string): Promise<NotificationPreferences> {
  const res = await privilegedFetch(env, `notification_preferences/${encodeURIComponent(uid)}`);
  if (!res.ok) return { ...DEFAULT_PREFERENCES };
  const doc = (await res.json().catch(() => null)) as any;
  return parsePreferences(doc?.fields);
}

async function savePreferences(
  env: Env,
  uid: string,
  preferences: NotificationPreferences,
  exists: boolean,
): Promise<void> {
  const now = new Date().toISOString();
  const fields: Record<string, unknown> = {
    userId: { stringValue: uid },
    messages: { booleanValue: preferences.messages },
    orders: { booleanValue: preferences.orders },
    community: { booleanValue: preferences.community },
    system: { booleanValue: preferences.system },
    updatedAt: { timestampValue: now },
  };
  if (!exists) fields.createdAt = { timestampValue: now };
  const path = exists
    ? `notification_preferences/${encodeURIComponent(uid)}?${Object.keys(fields).map((field) => `updateMask.fieldPaths=${field}`).join("&")}`
    : `notification_preferences?documentId=${encodeURIComponent(uid)}`;
  const res = await privilegedFetch(env, path, {
    method: exists ? "PATCH" : "POST",
    body: JSON.stringify({ fields }),
  });
  if (!res.ok) throw Errors.internal("Failed to save notification preferences");
}

notificationRoutes.get("/", async (c) => {
  const user = c.get("user");
  const ownDocs = await runQuery(c.env, {
    from: [{ collectionId: "notifications" }],
    where: { fieldFilter: { field: { fieldPath: "userId" }, op: "EQUAL", value: { stringValue: user.uid } } },
    orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
    limit: 50,
  });
  // Firestore cannot query for a missing field, so legacy broadcasts are found
  // with a bounded unfiltered scan and materialised per user before responding.
  const candidates = await runQuery(c.env, {
    from: [{ collectionId: "notifications" }],
    limit: 200,
  });
  const migrated = await Promise.all(
    candidates
      .filter(isLegacyBroadcast)
      .slice(0, 25)
      .map(async (doc) => {
        const created = await materializeLegacyBroadcast(c.env, user.uid, doc);
        return created?.ok ? await created.json().catch(() => null) : null;
      }),
  );
  const byId = new Map<string, any>();
  for (const doc of [...ownDocs, ...migrated.filter(Boolean)]) {
    const id = doc.name?.split("/").pop() as string | undefined;
    if (id) byId.set(id, doc);
  }
  const data = newestFirst([...byId.values()]).map(parseDoc).slice(0, 50);
  return c.json({ data });
});

notificationRoutes.get("/preferences", async (c) => {
  const preferences = await readPreferences(c.env, c.get("user").uid);
  return c.json({ data: preferences });
});

notificationRoutes.patch("/preferences", async (c) => {
  const parsed = preferenceSchema.safeParse(await c.req.json().catch(() => null));
  if (!parsed.success) throw Errors.validation("Invalid notification preferences", parsed.error.flatten());
  const current = await readPreferences(c.env, c.get("user").uid);
  const next: NotificationPreferences = {
    messages: parsed.data.messages ?? current.messages,
    orders: parsed.data.orders ?? current.orders,
    community: parsed.data.community ?? current.community,
    system: parsed.data.system ?? current.system,
  };
  const existing = await privilegedFetch(
    c.env,
    `notification_preferences/${encodeURIComponent(c.get("user").uid)}`,
  );
  await savePreferences(c.env, c.get("user").uid, next, existing.ok);
  return c.json({ data: next });
});

/** Mark every notification in the caller's inbox as read. */
notificationRoutes.patch("/read-all", async (c) => {
  const user = c.get("user");
  const res = await privilegedFetch(c.env, ":runQuery", {
    method: "POST",
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: "notifications" }],
        where: {
          compositeFilter: {
            op: "AND",
            filters: [
              { fieldFilter: { field: { fieldPath: "userId" }, op: "EQUAL", value: { stringValue: user.uid } } },
              { fieldFilter: { field: { fieldPath: "read" }, op: "EQUAL", value: { booleanValue: false } } },
            ],
          },
        },
        limit: 500,
      },
    }),
  });
  if (!res.ok) throw Errors.internal("Failed to load notifications");
  const rows = (await res.json()) as { document?: any }[];
  const ids = rows
    .map((r) => r.document?.name?.split("/").pop() as string | undefined)
    .filter((id): id is string => Boolean(id));
  const now = new Date().toISOString();
  await Promise.all(ids.map((id) => privilegedFetch(c.env, `notifications/${encodeURIComponent(id)}?updateMask.fieldPaths=read&updateMask.fieldPaths=updatedAt`, {
    method: "PATCH",
    body: JSON.stringify({ fields: { read: { booleanValue: true }, updatedAt: { timestampValue: now } } }),
  })));
  return c.json({ data: { updated: ids.length } });
});

notificationRoutes.patch("/:id/read", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const existing = await privilegedFetch(c.env, `notifications/${encodeURIComponent(id)}`);
  if (!existing.ok) throw Errors.notFound("Notification not found");
  const doc = (await existing.json()) as any;

  // A client may still hold the id of an unowned legacy broadcast. Mark the
  // per-user copy instead so global history is never mutated by a student.
  let targetId = id;
  if (doc.fields?.userId?.stringValue !== user.uid) {
    if (!isLegacyBroadcast(doc)) throw Errors.forbidden();
    const copy = await materializeLegacyBroadcast(c.env, user.uid, doc);
    if (!copy?.ok) throw Errors.forbidden();
    targetId = `${user.uid}_${id}`;
  }

  const now = new Date().toISOString();
  await privilegedFetch(c.env, `notifications/${encodeURIComponent(targetId)}?updateMask.fieldPaths=read&updateMask.fieldPaths=updatedAt`, {
    method: "PATCH",
    body: JSON.stringify({ fields: { read: { booleanValue: true }, updatedAt: { timestampValue: now } } }),
  });
  return c.json({ data: { id: targetId, read: true } });
});

/** Resolve role/university targeting into concrete user IDs on the server. */
async function resolveRecipients(
  c: any,
  targetRole?: string,
  targetUniversityId?: string,
): Promise<string[]> {
  const filters: any[] = [];
  if (targetRole) {
    filters.push({
      fieldFilter: { field: { fieldPath: "role" }, op: "EQUAL", value: { stringValue: targetRole } },
    });
  }
  if (targetUniversityId) {
    filters.push({
      fieldFilter: { field: { fieldPath: "universityId" }, op: "EQUAL", value: { stringValue: targetUniversityId } },
    });
  }
  const body: any = {
    structuredQuery: {
      from: [{ collectionId: "users" }],
      limit: 1000,
    },
  };
  if (filters.length === 1) body.structuredQuery.where = filters[0];
  if (filters.length > 1) body.structuredQuery.where = { compositeFilter: { op: "AND", filters } };
  const res = await privilegedFetch(c.env as Env, ":runQuery", {
    method: "POST",
    body: JSON.stringify(body),
  });
  if (!res.ok) throw Errors.internal("Failed to resolve recipients");
  const rows = (await res.json()) as { document?: any }[];
  return rows
    .map((r) => r.document?.name?.split("/").pop() as string | undefined)
    .filter((uid): uid is string => Boolean(uid));
}

const sendSchema = z.object({
  title: z.string().min(1).max(120),
  body: z.string().min(1).max(1000),
  type: z.enum(["announcement", "alert", "message", "broadcast", "system"]).default("announcement"),
  route: z.string().max(200).optional(),
  targetId: z.string().max(128).optional(),
  targetUniversityId: z.string().min(1).optional(),
  targetRole: z.string().min(1).optional(),
  userIds: z.array(z.string().min(1)).max(1000).optional(),
});

notificationRoutes.post("/send", async (c) => {
  const user = c.get("user");
  if (!NOTIFICATION_ADMIN_ROLES.includes(user.role)) throw Errors.forbidden();
  const parsed = sendSchema.safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid notification", parsed.error.flatten());
  const { title, body: message, targetUniversityId, targetRole } = parsed.data;
  const { type, route, targetId } = parsed.data;

  const explicitIds = parsed.data.userIds ?? [];
  const targeted = explicitIds.length > 0 || Boolean(targetRole || targetUniversityId);
  let recipients = explicitIds;
  if (explicitIds.length === 0 && (targetRole || targetUniversityId)) {
    recipients = await resolveRecipients(c, targetRole, targetUniversityId);
  } else if (!targeted) {
    // Broadcasts are materialised per user; an unowned doc would be invisible
    // in every user's inbox query.
    recipients = await resolveRecipients(c);
  }
  recipients = [...new Set(recipients)];

  const now = new Date().toISOString();
  const notificationId = crypto.randomUUID();
  const targetLabel = explicitIds.length
    ? `${explicitIds.length} users`
    : targetRole
      ? `role:${targetRole}${targetUniversityId ? `@${targetUniversityId}` : ""}`
      : targetUniversityId
        ? `university:${targetUniversityId}`
        : "all";

  // Every send writes one owner-readable notification document per recipient.
  for (const uid of recipients) {
    const docId = crypto.randomUUID();
    await privilegedFetch(c.env, `notifications?documentId=${docId}`, {
      method: "POST",
      body: JSON.stringify({
        fields: {
          id: { stringValue: docId },
          userId: { stringValue: uid },
          adminNotificationId: { stringValue: notificationId },
          title: { stringValue: title },
          body: { stringValue: message },
          type: { stringValue: targeted ? type : "broadcast" },
          ...(route ? { route: { stringValue: route } } : {}),
          ...(targetId ? { targetId: { stringValue: targetId } } : {}),
          ...(targetRole ? { targetRole: { stringValue: targetRole } } : {}),
          ...(targetUniversityId ? { universityId: { stringValue: targetUniversityId } } : {}),
          read: { booleanValue: false },
          createdAt: { timestampValue: now },
        },
      }),
    });
  }
  if (!targeted) {
    await sendFcm(c.env, {
      topic: "all",
      title,
      body: message,
      data: { notificationId, route: route ?? "", targetId: targetId ?? "" },
    });
  } else {
    await Promise.allSettled(
      recipients.map((uid) =>
        sendFcmToUser(c.env, uid, {
          title,
          body: message,
          data: { notificationId, route: route ?? "", targetId: targetId ?? "" },
        }),
      ),
    );
  }

  await privilegedFetch(c.env, `admin_notifications?documentId=${notificationId}`, {
    method: "POST",
    body: JSON.stringify({
      fields: {
        id: { stringValue: notificationId },
        title: { stringValue: title },
        body: { stringValue: message },
        targetType: { stringValue: targeted ? "targeted" : "broadcast" },
        type: { stringValue: type },
        ...(route ? { route: { stringValue: route } } : {}),
        ...(targetId ? { targetId: { stringValue: targetId } } : {}),
        target: { stringValue: targetLabel },
        recipientCount: { integerValue: String(targeted ? recipients.length : 0) },
        sentBy: { stringValue: user.uid },
        createdAt: { timestampValue: now },
      },
    }),
  });

  await writeAudit(c.env, {
    actorId: user.uid,
    action: "notification.send",
    targetType: "notification",
    targetId: notificationId,
    ...(user.universityId ? { universityId: user.universityId } : {}),
    details: { recipients: targetLabel },
  });
  return c.json({ data: { id: notificationId, recipients: recipients.length } }, 201);
});

notificationRoutes.get("/admin/history", async (c) => {
  const user = c.get("user");
  if (!NOTIFICATION_ADMIN_ROLES.includes(user.role)) throw Errors.forbidden();
  const body = {
    structuredQuery: {
      from: [{ collectionId: "admin_notifications" }],
      orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
      limit: 100,
    },
  };
  const res = await privilegedFetch(c.env, ":runQuery", {
    method: "POST",
    body: JSON.stringify(body),
  });
  if (!res.ok) throw Errors.internal("Failed to load notification history");
  const rows = (await res.json()) as { document?: any }[];
  return c.json({ data: rows.map((r) => r.document).filter(Boolean).map(parseDoc) });
});

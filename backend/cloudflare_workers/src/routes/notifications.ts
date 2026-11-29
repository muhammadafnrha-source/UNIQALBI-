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

notificationRoutes.get("/", async (c) => {
  const user = c.get("user");
  const body: any = {
    structuredQuery: {
      from: [{ collectionId: "notifications" }],
      where: { fieldFilter: { field: { fieldPath: "userId" }, op: "EQUAL", value: { stringValue: user.uid } } },
      orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
      limit: 50,
    },
  };
  const res = await privilegedFetch(c.env, ":runQuery", {
    method: "POST",
    body: JSON.stringify(body),
  });
  if (!res.ok) return c.json({ data: [] });
  const rows = (await res.json()) as { document?: unknown }[];
  return c.json({ data: rows.map((r) => r.document).filter(Boolean).map(parseDoc) });
});

notificationRoutes.patch("/:id/read", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const now = new Date().toISOString();
  await privilegedFetch(c.env, `notifications/${encodeURIComponent(id)}?updateMask.fieldPaths=read&updateMask.fieldPaths=updatedAt`, {
    method: "PATCH",
    body: JSON.stringify({ fields: { read: { booleanValue: true }, updatedAt: { timestampValue: now } } }),
  });
  return c.json({ data: { id, read: true } });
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
  if (filters.length === 0) return [];

  const body = {
    structuredQuery: {
      from: [{ collectionId: "users" }],
      where: filters.length === 1 ? filters[0] : { compositeFilter: { op: "AND", filters } },
      limit: 1000,
    },
  };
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

  const explicitIds = parsed.data.userIds ?? [];
  const targeted = explicitIds.length > 0 || Boolean(targetRole || targetUniversityId);
  let recipients = explicitIds;
  if (explicitIds.length === 0 && (targetRole || targetUniversityId)) {
    recipients = await resolveRecipients(c, targetRole, targetUniversityId);
  }

  const now = new Date().toISOString();
  const notificationId = crypto.randomUUID();
  const targetLabel = explicitIds.length
    ? `${explicitIds.length} users`
    : targetRole
      ? `role:${targetRole}${targetUniversityId ? `@${targetUniversityId}` : ""}`
      : targetUniversityId
        ? `university:${targetUniversityId}`
        : "all";

  if (!targeted) {
    // True broadcast: one in-app doc plus a topic message.
    await privilegedFetch(c.env, `notifications?documentId=${notificationId}`, {
      method: "POST",
      body: JSON.stringify({
        fields: {
          id: { stringValue: notificationId },
          title: { stringValue: title },
          body: { stringValue: message },
          type: { stringValue: "broadcast" },
          read: { booleanValue: false },
          createdAt: { timestampValue: now },
        },
      }),
    });
    await sendFcm(c.env, {
      topic: "all",
      title,
      body: message,
      data: { notificationId },
    });
  } else {
    // Targeted sends write a notification for each resolved user, so role and
    // university targeting never silently degrades into a broadcast to "all".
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
            type: { stringValue: "targeted" },
            ...(targetRole ? { targetRole: { stringValue: targetRole } } : {}),
            ...(targetUniversityId ? { universityId: { stringValue: targetUniversityId } } : {}),
            read: { booleanValue: false },
            createdAt: { timestampValue: now },
          },
        }),
      });
    }
    await Promise.allSettled(
      recipients.map((uid) =>
        sendFcmToUser(c.env, uid, { title, body: message, data: { notificationId } }),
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
  return c.json({ data: { id: notificationId, recipients: targeted ? recipients.length : null } }, 201);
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

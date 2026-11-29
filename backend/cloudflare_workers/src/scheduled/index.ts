// src/scheduled/index.ts
import type { Env } from "../types";
import { deleteObject } from "../security/r2";
import {
  completeDeletionJob,
  createDeletionJob,
  privilegedFetch,
} from "../services/firestore";

export async function handleScheduled(event: ScheduledEvent, env: Env) {
  const cron = event.cron;
  if (cron === "*/5 * * * *") {
    await cleanupExpiredSnaps(env);
    await retryDeletionJobs(env);
  } else if (cron === "0 * * * *") {
    await cleanupOrphanedMedia(env);
  } else if (cron === "0 2 * * *") {
    await aggregateAnalytics(env);
  }
}

async function cleanupExpiredSnaps(env: Env) {
  // Find snaps past expiresAt that were never viewed.
  const res = await privilegedFetch(env, ":runQuery", {
    method: "POST",
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: "uniqsnap" }],
        where: {
          fieldFilter: {
            field: { fieldPath: "status" },
            op: "IN",
            value: {
              arrayValue: {
                values: [
                  { stringValue: "sent" },
                  { stringValue: "delivered" },
                  { stringValue: "viewing" },
                ],
              },
            },
          },
        },
        limit: 200,
      },
    }),
  });
  if (!res.ok) return;
  const rows = (await res.json()) as { document?: any }[];
  const now = Date.now();
  for (const r of rows) {
    const d = r.document;
    if (!d) continue;
    const expiresAt = new Date(d.fields?.expiresAt?.timestampValue ?? 0).getTime();
    if (now < expiresAt) continue;
    const key = d.fields?.r2Key?.stringValue as string | undefined;
    const thumb = d.fields?.thumbnailKey?.stringValue as string | undefined;
    const id = d.fields?.id?.stringValue as string | undefined;
    const name = d.name?.split("/").pop() as string | undefined;
    const snapId = id ?? name;

    let deletionStatus = "deleted";
    if (key) {
      try {
        await deleteObject(env, "ephemeral", key);
        if (thumb) await deleteObject(env, "ephemeral", thumb);
      } catch (e) {
        console.error("delete failed", e);
        deletionStatus = "pending";
        if (snapId) {
          try {
            await createDeletionJob(env, {
              targetType: "uniqsnap",
              targetId: snapId,
              targetKey: key,
              reason: "expired",
              ...(thumb ? { thumbnailKey: thumb } : {}),
            });
          } catch (jobError) {
            console.error("deletion job creation failed", jobError);
          }
        }
      }
    }

    if (snapId) {
      await privilegedFetch(
        env,
        `uniqsnap/${snapId}?updateMask.fieldPaths=status&updateMask.fieldPaths=deletionStatus&updateMask.fieldPaths=updatedAt`,
        {
          method: "PATCH",
          body: JSON.stringify({
            fields: {
              status: { stringValue: "expired" },
              deletionStatus: { stringValue: deletionStatus },
              updatedAt: { timestampValue: new Date().toISOString() },
            },
          }),
        },
      );
    }
  }
}

async function retryDeletionJobs(env: Env) {
  const res = await privilegedFetch(env, "deletion_jobs?pageSize=100");
  if (!res.ok) return;
  const d = (await res.json()) as { documents?: any[] };
  for (const job of d.documents ?? []) {
    const f = job.fields;
    const status = f?.status?.stringValue;
    if (status !== "pending" && status !== "failed") continue;
    const key = f?.targetKey?.stringValue as string | undefined;
    const id = f?.id?.stringValue as string | undefined;
    const thumb = f?.thumbnailKey?.stringValue as string | undefined;
    if (!key || !id) continue;
    const attempts = parseInt(f?.attempts?.integerValue ?? "0", 10);
    if (attempts > 10) continue;
    try {
      await deleteObject(env, "ephemeral", key);
      if (thumb) await deleteObject(env, "ephemeral", thumb);
      await completeDeletionJob(env, id, attempts + 1, false);
      // Close the loop on the source document when it is a snap.
      const targetId = f?.targetId?.stringValue as string | undefined;
      if (f?.targetType?.stringValue === "uniqsnap" && targetId) {
        await privilegedFetch(
          env,
          `uniqsnap/${targetId}?updateMask.fieldPaths=deletionStatus&updateMask.fieldPaths=updatedAt`,
          {
            method: "PATCH",
            body: JSON.stringify({
              fields: {
                deletionStatus: { stringValue: "deleted" },
                updatedAt: { timestampValue: new Date().toISOString() },
              },
            }),
          },
        );
      }
    } catch {
      await completeDeletionJob(env, id, attempts + 1, true);
    }
  }
}

async function cleanupOrphanedMedia(env: Env) {
  // Full R2 scan is intentionally skipped on the free tier; expiry and
  // deletion-job retries above cover all media that the app creates.
  console.log("orphan cleanup tick", env.ENVIRONMENT);
}

async function aggregateAnalytics(env: Env) {
  // Daily rollups are derived from Firestore collections in the admin API.
  console.log("analytics aggregation tick", env.ENVIRONMENT);
}

// Privileged Firestore REST helpers. Rules deliberately deny client writes to
// audit_logs, deletion_jobs and analytics; the Worker uses its service account.
import type { Env } from "../types";
import { getGoogleAccessToken, SCOPES } from "./googleAuth";

export const firestoreBase = (env: Env) =>
  `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;

/** Firestore REST request authenticated as the Worker service account. */
export async function privilegedFetch(
  env: Env,
  path: string,
  init: RequestInit = {},
): Promise<Response> {
  const token = await getGoogleAccessToken(env, SCOPES.datastore);
  const headers = new Headers(init.headers);
  headers.set("Authorization", `Bearer ${token}`);
  headers.set("Content-Type", "application/json");
  return fetch(`${firestoreBase(env)}/${path.replace(/^\//, "")}`, {
    ...init,
    headers,
  });
}

export interface AuditEntry {
  actorId: string;
  action: string;
  targetType: string;
  targetId: string;
  universityId?: string;
  details?: Record<string, string>;
}

/** Append an immutable audit entry. Never fails the originating request. */
export async function writeAudit(env: Env, entry: AuditEntry): Promise<void> {
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const fields: Record<string, unknown> = {
    id: { stringValue: id },
    actorId: { stringValue: entry.actorId },
    action: { stringValue: entry.action },
    targetType: { stringValue: entry.targetType },
    targetId: { stringValue: entry.targetId },
    createdAt: { timestampValue: now },
  };
  if (entry.universityId !== undefined) {
    fields.universityId = { stringValue: entry.universityId };
  }
  if (entry.details !== undefined) {
    fields.details = { stringValue: JSON.stringify(entry.details) };
  }
  try {
    const res = await privilegedFetch(
      env,
      `audit_logs?documentId=${id}`,
      { method: "POST", body: JSON.stringify({ fields }) },
    );
    if (!res.ok) console.error("audit write failed", res.status);
  } catch (e) {
    console.error("audit write failed", e);
  }
}

export interface DeletionJob {
  targetType: string;
  targetId: string;
  targetKey: string;
  reason: string;
  thumbnailKey?: string;
}

/** Queue a media deletion for the scheduled retry worker. */
export async function createDeletionJob(
  env: Env,
  job: DeletionJob,
): Promise<string> {
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const fields: Record<string, unknown> = {
    id: { stringValue: id },
    targetType: { stringValue: job.targetType },
    targetId: { stringValue: job.targetId },
    targetKey: { stringValue: job.targetKey },
    reason: { stringValue: job.reason },
    attempts: { integerValue: "0" },
    status: { stringValue: "pending" },
    createdAt: { timestampValue: now },
    updatedAt: { timestampValue: now },
  };
  if (job.thumbnailKey !== undefined) {
    fields.thumbnailKey = { stringValue: job.thumbnailKey };
  }
  const res = await privilegedFetch(
    env,
    `deletion_jobs?documentId=${id}`,
    { method: "POST", body: JSON.stringify({ fields }) },
  );
  if (!res.ok) throw new Error(`Failed to queue deletion job: ${res.status}`);
  return id;
}

export async function completeDeletionJob(
  env: Env,
  id: string,
  attempts: number,
  failed: boolean,
): Promise<void> {
  const mask = failed
    ? ["attempts", "status", "updatedAt"]
    : ["status", "updatedAt"];
  const fields: Record<string, unknown> = failed
    ? {
        attempts: { integerValue: String(attempts) },
        status: { stringValue: "failed" },
        updatedAt: { timestampValue: new Date().toISOString() },
      }
    : {
        status: { stringValue: "completed" },
        updatedAt: { timestampValue: new Date().toISOString() },
      };
  const query = mask.map((m) => `updateMask.fieldPaths=${m}`).join("&");
  await privilegedFetch(env, `deletion_jobs/${id}?${query}`, {
    method: "PATCH",
    body: JSON.stringify({ fields }),
  });
}

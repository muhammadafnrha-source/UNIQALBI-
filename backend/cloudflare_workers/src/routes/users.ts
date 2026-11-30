// src/routes/users.ts
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import { getGoogleAccessToken, SCOPES } from "../services/googleAuth";
import { privilegedFetch } from "../services/firestore";
import { patchDocument, queryDocuments } from "../services/firestoreDocs";
import { assertUniversityScope, getUserDoc } from "../middleware/auth";
import { normalizeDisplayName } from "./community";

export const userRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

const FS = (env: Env) => `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;

/** Search directory users by display name (or email) prefix for recipient pickers. */
userRoutes.get("/search", async (c) => {
  const q = (c.req.query("q") ?? "").trim();
  if (q.length < 2) return c.json({ data: [] });
  const caller = c.get("user");
  const requestedUniversityId = c.req.query("universityId");
  assertUniversityScope(caller, requestedUniversityId ?? undefined);
  const universityId = requestedUniversityId ?? caller.universityId;
  const token = await getGoogleAccessToken(c.env, SCOPES.datastore);
  const upper = `${q}\uf8ff`;
  const filters: any[] = [
    { fieldFilter: { field: { fieldPath: "displayName" }, op: "GREATER_THAN_OR_EQUAL", value: { stringValue: q } } },
    { fieldFilter: { field: { fieldPath: "displayName" }, op: "LESS_THAN_OR_EQUAL", value: { stringValue: upper } } },
  ];
  if (universityId) {
    filters.push({ fieldFilter: { field: { fieldPath: "universityId" }, op: "EQUAL", value: { stringValue: universityId } } });
  }
  const res = await fetch(`${FS(c.env)}/:runQuery`, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: "users" }],
        where: { compositeFilter: { op: "AND", filters } },
        limit: 20,
      },
    }),
  });
  if (!res.ok) throw Errors.internal("User search failed");
  const rows = (await res.json()) as { document?: any }[];
  const data = rows
    .map((r) => r.document)
    .filter(Boolean)
    .map((d: any) => ({
      id: d.name?.split("/").pop(),
      displayName: d.fields?.displayName?.stringValue ?? "",
      email: d.fields?.email?.stringValue ?? "",
      photoUrl: d.fields?.photoUrl?.stringValue,
    }));
  return c.json({ data });
});

/**
 * Keep denormalised community author badges in sync after a profile patch.
 * Best-effort by design: a community write failure must not fail /api/me.
 */
export async function syncCommunityAuthor(
  env: Env,
  uid: string,
  patch: { displayName?: string; photoUrl?: string | null },
): Promise<void> {
  try {
    const current = await getUserDoc(env, uid);
    const displayName = normalizeDisplayName(patch.displayName ?? current?.displayName);
    const photoUrl = Object.prototype.hasOwnProperty.call(patch, "photoUrl")
      ? patch.photoUrl ?? null
      : typeof current?.photoUrl === "string" && current.photoUrl.trim()
        ? current.photoUrl.trim()
        : null;
    const fields = {
      authorDisplayName: displayName,
      authorPhotoUrl: photoUrl,
      updatedAt: new Date().toISOString(),
    };
    for (const collection of ["community_posts", "community_comments"]) {
      const docs = await queryDocuments(env, collection, [
        { field: "authorId", value: uid },
      ], { limit: 500 });
      for (const doc of docs) {
        if (!doc.id) continue;
        await patchDocument(env, `${collection}/${encodeURIComponent(doc.id)}`, fields);
      }
    }
  } catch (error) {
    console.warn("community author sync failed", error);
  }
}

const updateMeSchema = z.object({
  displayName: z.string().min(1).max(80).optional(),
  phone: z.string().max(20).optional(),
  // null removes the avatar; Firestore stores an explicit nullValue.
  photoUrl: z.union([z.string().url(), z.null()]).optional(),
  address: z.string().max(200).optional(),
  emergencyContact: z.string().max(100).optional(),
  facultyId: z.string().optional(),
  departmentId: z.string().optional(),
  degreeProgrammeId: z.string().optional(),
  academicYear: z.string().optional(),
  universityId: z.string().min(1).optional(),
});

userRoutes.get("/", async (c) => {
  const user = c.get("user");
  // Fetch full profile from Firestore
  const url = `https://firestore.googleapis.com/v1/projects/${c.env.FIREBASE_PROJECT_ID}/databases/(default)/documents/users/${user.uid}`;
  const res = await fetch(url, { headers: { Authorization: `Bearer ${user.rawToken}` } });
  if (!res.ok) throw Errors.notFound("User not found");
  const doc = await res.json();
  return c.json({ data: doc });
});

userRoutes.patch("/", async (c) => {
  const user = c.get("user");
  const body = await c.req.json();
  const parsed = updateMeSchema.safeParse(body);
  if (!parsed.success) throw Errors.validation("Invalid input", parsed.error.flatten());

  // A student may choose a university only if it exists and is active. This
  // check runs server-side with the Worker's service account so the user doc
  // update cannot be used to point at an arbitrary or deleted university.
  if (parsed.data.universityId) {
    const universityId = encodeURIComponent(parsed.data.universityId);
    const universityRes = await privilegedFetch(c.env, `universities/${universityId}`);
    if (!universityRes.ok) throw Errors.validation("University not found");
    const university = (await universityRes.json()) as {
      fields?: { status?: { stringValue?: string } };
    };
    const status = university.fields?.status?.stringValue ?? "active";
    if (status === "inactive") throw Errors.validation("University is not active");
  }

  // Build Firestore update mask
  const fields: Record<string, unknown> = {};
  const mask: string[] = [];
  for (const [k, v] of Object.entries(parsed.data)) {
    if (v === undefined) continue;
    fields[k] = v === null ? { nullValue: null } : typeof v === "string" ? { stringValue: v } : v;
    mask.push(k);
  }
  fields.updatedAt = { timestampValue: new Date().toISOString() };
  mask.push("updatedAt");

  // Use the service account here: the Firestore rules intentionally do not let
  // students self-assign universityId, but this validated Worker path may do so.
  const path = `users/${encodeURIComponent(user.uid)}?updateMask.fieldPaths=${mask.join("&updateMask.fieldPaths=")}`;
  const res = await privilegedFetch(c.env, path, {
    method: "PATCH",
    body: JSON.stringify({ fields }),
  });
  if (!res.ok) throw Errors.internal("Failed to update profile");
  await syncCommunityAuthor(c.env, user.uid, {
    ...(parsed.data.displayName !== undefined ? { displayName: parsed.data.displayName } : {}),
    ...(parsed.data.photoUrl !== undefined ? { photoUrl: parsed.data.photoUrl } : {}),
  });
  return c.json({ data: await res.json() });
});

userRoutes.post("/delete-request", async (c) => {
  const user = c.get("user");
  // The Admin moderation console consumes `deletion_requests` as a real queue.
  // Include targetId/universityId so scope checks and resolution can act on the
  // account without guessing from the request id.
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const doc = {
    fields: {
      id: { stringValue: id },
      userId: { stringValue: user.uid },
      targetId: { stringValue: user.uid },
      targetType: { stringValue: "account" },
      universityId: user.universityId ? { stringValue: user.universityId } : { nullValue: null },
      status: { stringValue: "pending" },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await privilegedFetch(c.env, `deletion_requests?documentId=${id}`, {
    method: "POST",
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to submit deletion request");
  return c.json({ data: { id, status: "pending" } }, 202);
});

import { beforeEach, describe, expect, it, vi } from "vitest";
import { Hono } from "hono";
import type { Env, Variables } from "../types";

vi.mock("../services/firestore", () => ({
  privilegedFetch: vi.fn(),
  createDeletionJob: vi.fn(async () => "job-1"),
  completeDeletionJob: vi.fn(async () => undefined),
}));

vi.mock("../security/r2", () => ({
  r2Bucket: vi.fn(() => ({ head: vi.fn(async () => ({})) })),
  presignPut: vi.fn(async () => "https://upload.test/put"),
  presignGet: vi.fn(async () => "https://upload.test/get"),
  deleteObject: vi.fn(async () => undefined),
}));

import { privilegedFetch } from "../services/firestore";
import { deleteObject, presignPut } from "../security/r2";
import { uniqsnapRoutes } from "../routes/uniqsnap";
import { handleScheduled } from "../scheduled";
import { resolveUniqSnapWindow } from "../services/uniqsnapWindows";

const prefix = "projects/uniqalbi-test/databases/(default)/documents/";
const future = () => new Date(Date.now() + 3600_000).toISOString();
const past = () => new Date(Date.now() - 3600_000).toISOString();

interface StoredDoc {
  name: string;
  fields: Record<string, any>;
  updateTime: string;
}

let docs: Map<string, StoredDoc>;
let revision = 0;

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function putDoc(path: string, fields: Record<string, any>): StoredDoc {
  revision += 1;
  const doc: StoredDoc = {
    name: `${prefix}${path}`,
    fields,
    updateTime: new Date(Date.UTC(2030, 0, 1, 0, 0, revision)).toISOString(),
  };
  docs.set(path, doc);
  return doc;
}

function scalar(value: any): any {
  if (!value) return undefined;
  if ("stringValue" in value) return value.stringValue;
  if ("integerValue" in value) return Number(value.integerValue);
  if ("timestampValue" in value) return value.timestampValue;
  if ("booleanValue" in value) return value.booleanValue;
  return undefined;
}

function matchesFilter(fields: Record<string, any>, filter: any): boolean {
  if (filter?.fieldFilter) {
    const ff = filter.fieldFilter;
    const actual = fields[ff.field.fieldPath];
    if (ff.op === "EQUAL") return scalar(actual) === scalar(ff.value);
    if (ff.op === "IN") {
      return (ff.value.arrayValue?.values ?? []).some((v: any) => scalar(v) === scalar(actual));
    }
    if (ff.op === "GREATER_THAN_OR_EQUAL") return scalar(actual) >= scalar(ff.value);
    if (ff.op === "LESS_THAN_OR_EQUAL") return scalar(actual) <= scalar(ff.value);
    return false;
  }
  if (filter?.compositeFilter) {
    return filter.compositeFilter.filters.every((f: any) => matchesFilter(fields, f));
  }
  return true;
}

function firestoreImpl(_env: Env, path: string, init: RequestInit = {}): Promise<Response> {
  const method = init.method ?? "GET";
  const question = path.indexOf("?");
  const clean = question === -1 ? path : path.slice(0, question);
  const query = question === -1 ? "" : path.slice(question + 1);
  const params = new URLSearchParams(query);
  const body = init.body ? JSON.parse(String(init.body)) : {};

  if (clean === ":runQuery" && method === "POST") {
    const structured = body.structuredQuery ?? {};
    const collection = structured.from?.[0]?.collectionId;
    let rows = [...docs.entries()]
      .filter(([docPath]) => docPath.startsWith(`${collection}/`))
      .map(([, doc]) => doc)
      .filter((doc) => matchesFilter(doc.fields, structured.where));
    const orderField = structured.orderBy?.[0]?.field?.fieldPath;
    if (orderField) {
      const descending = structured.orderBy?.[0]?.direction === "DESCENDING";
      rows = rows.sort((a, b) => {
        const left = String(scalar(a.fields[orderField]) ?? "");
        const right = String(scalar(b.fields[orderField]) ?? "");
        return descending ? right.localeCompare(left) : left.localeCompare(right);
      });
    }
    if (structured.limit) rows = rows.slice(0, structured.limit);
    return Promise.resolve(json(rows.map((doc) => ({ document: { name: doc.name, fields: doc.fields } }))));
  }

  if (method === "POST" && params.has("documentId")) {
    const id = params.get("documentId")!;
    const docPath = `${clean}/${id}`;
    if (docs.has(docPath)) return Promise.resolve(json({ error: "already exists" }, 409));
    const doc = putDoc(docPath, body.fields ?? {});
    return Promise.resolve(json({ name: doc.name, fields: doc.fields, updateTime: doc.updateTime }, 201));
  }

  if (method === "GET") {
    const doc = docs.get(clean);
    if (doc) return Promise.resolve(json({ name: doc.name, fields: doc.fields, updateTime: doc.updateTime }));
    if (clean === "deletion_jobs") {
      return Promise.resolve(json({
        documents: [...docs.entries()]
          .filter(([p]) => p.startsWith("deletion_jobs/"))
          .map(([, d]) => ({ name: d.name, fields: d.fields })),
      }));
    }
    return Promise.resolve(json({ error: "missing" }, 404));
  }

  if (method === "PATCH") {
    const doc = docs.get(clean);
    if (!doc) return Promise.resolve(json({ error: "missing" }, 404));
    const precondition = params.get("currentDocument.updateTime");
    if (precondition && precondition !== doc.updateTime) {
      return Promise.resolve(json({ error: "conflict" }, 400));
    }
    const next = putDoc(clean, { ...doc.fields, ...(body.fields ?? {}) });
    return Promise.resolve(json({ name: next.name, fields: next.fields, updateTime: next.updateTime }));
  }

  if (method === "DELETE") {
    docs.delete(clean);
    return Promise.resolve(json({}));
  }

  return Promise.resolve(json({ error: "not found" }, 404));
}

const env = {
  ENVIRONMENT: "test",
  FIREBASE_PROJECT_ID: "uniqalbi-test",
  UNIQSNAP_TIMEZONE: "Asia/Colombo",
} as unknown as Env;

function makeApp(defaultUid = "u1") {
  const app = new Hono<{ Bindings: Env; Variables: Variables }>();
  app.use("*", async (c, next) => {
    const uid = c.req.header("X-Uid") ?? defaultUid;
    c.set("user", {
      uid,
      email: `${uid}@example.com`,
      role: "student",
      universityId: c.req.header("X-University") ?? "uni-a",
      permissions: [],
      rawToken: "token",
    });
    await next();
  });
  app.onError((err, c) => {
    const e = err as { code?: string; status?: number; message?: string };
    return c.json(
      { error: { code: e.code ?? "INTERNAL", message: e.message ?? "Error" } },
      (e.status ?? 500) as 400,
    );
  });
  app.route("/uniqsnap", uniqsnapRoutes);
  return app;
}

const app = makeApp();

function seedUser(uid = "u1", universityId = "uni-a", displayName = "Uni One") {
  putDoc(`users/${uid}`, {
    uid: { stringValue: uid },
    displayName: { stringValue: displayName },
    universityId: { stringValue: universityId },
  });
}

function seedSnap(id: string, overrides: Record<string, any> = {}) {
  const createdAt = new Date().toISOString();
  const window = resolveUniqSnapWindow(new Date(), "Asia/Colombo");
  putDoc(`uniqsnap/${id}`, {
    id: { stringValue: id },
    senderId: { stringValue: "u1" },
    universityId: { stringValue: "uni-a" },
    senderDisplayName: { stringValue: "Uni One" },
    audience: { stringValue: "university" },
    mediaType: { stringValue: "photo" },
    r2Key: { stringValue: `uniqsnap/u1/${id}.jpg` },
    sizeBytes: { integerValue: "100" },
    status: { stringValue: "active" },
    windowKey: { stringValue: window.key },
    windowDate: { stringValue: window.windowDate },
    expiresAt: { timestampValue: future() },
    deletionStatus: { stringValue: "none" },
    viewCount: { integerValue: "0" },
    createdAt: { timestampValue: createdAt },
    updatedAt: { timestampValue: createdAt },
    ...overrides,
  });
}

function authorize(body: Record<string, unknown> = {}) {
  return app.request("/uniqsnap/upload-auth", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ mediaType: "photo", sizeBytes: 100, mimeType: "image/jpeg", ...body }),
  }, env);
}

function createSnap(snapId: string) {
  return app.request("/uniqsnap", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      snapId,
      key: `uniqsnap/u1/00000000-0000-4000-8000-${snapId.padStart(12, "0")}.jpg`,
      mediaType: "photo",
      sizeBytes: 100,
    }),
  }, env);
}

beforeEach(() => {
  docs = new Map();
  revision = 0;
  vi.clearAllMocks();
  vi.mocked(privilegedFetch).mockImplementation(firestoreImpl as any);
});

describe("UniqSnap windows and quota", () => {
  it("derives window keys from the configured timezone and local day", () => {
    const morning = resolveUniqSnapWindow(new Date("2026-06-01T23:30:00Z"), "Asia/Colombo");
    expect(morning).toMatchObject({
      key: "morning",
      label: "🌅 Morning",
      windowDate: "2026-06-02",
      timezone: "Asia/Colombo",
      windowStartAt: "2026-06-01T23:30:00.000Z",
    });

    const midnight = resolveUniqSnapWindow(new Date("2026-06-01T18:30:00Z"), "Asia/Colombo");
    expect(midnight).toMatchObject({ key: "midnight", label: "🌌 Midnight", windowDate: "2026-06-02" });

    const night = resolveUniqSnapWindow(new Date("2026-06-01T14:00:00Z"), "Asia/Colombo");
    expect(night.key).toBe("night");

    const lunch = resolveUniqSnapWindow(new Date("2026-06-01T12:30:00Z"), "UTC");
    expect(lunch).toMatchObject({ key: "lunch", label: "☀️ Lunch / Afternoon" });
  });

  it("reports remaining slots from the counter doc", async () => {
    seedUser();
    const window = resolveUniqSnapWindow(new Date(), "Asia/Colombo");
    putDoc(`uniqsnap_window_counts/u1_${window.windowDate}_${window.key}`, {
      count: { integerValue: "2" },
    });

    const res = await app.request("/uniqsnap/window-status", {}, env);
    expect(res.status).toBe(200);
    expect(((await res.json()) as any).data).toMatchObject({
      key: window.key,
      windowDate: window.windowDate,
      remaining: 1,
      limit: 3,
      timezone: "Asia/Colombo",
    });
  });

  it("authorizes uploads without a recipient and caps creation at three per window", async () => {
    seedUser();
    const auth = await authorize();
    expect(auth.status).toBe(200);
    expect(presignPut).toHaveBeenCalled();
    const authData = ((await auth.json()) as any).data;
    expect(authData).toMatchObject({ expiresIn: 300, key: authData.key });
    expect(authData.key.startsWith(`uniqsnap/u1/${authData.snapId}.`)).toBe(true);
    expect(authData.windowKey).toBeTruthy();
    expect(authData.windowDate).toBeTruthy();
    expect(authData.expiresAt).toBeTruthy();

    for (let i = 1; i <= 3; i += 1) {
      const created = await createSnap(`00000000000${i}`);
      expect(created.status).toBe(201);
      expect(((await created.json()) as any).data).toMatchObject({
        status: "active",
        windowKey: authData.windowKey,
        windowDate: authData.windowDate,
      });
    }
    const snap = docs.get(`uniqsnap/000000000001`)!;
    expect(snap.fields.audience.stringValue).toBe("university");
    expect(snap.fields.senderDisplayName.stringValue).toBe("Uni One");
    expect(snap.fields.viewCount.integerValue).toBe("0");

    const rejected = await createSnap("000000000004");
    expect(rejected.status).toBe(429);
    const window = resolveUniqSnapWindow(new Date(), "Asia/Colombo");
    expect(docs.get(`uniqsnap_window_counts/u1_${window.windowDate}_${window.key}`)!.fields.count.integerValue).toBe("3");
  });
});

describe("UniqSnap university feed", () => {
  it("serves active same-university snaps from both /feed and /inbox", async () => {
    const window = resolveUniqSnapWindow(new Date(), "Asia/Colombo");
    seedSnap("own-1", {
      createdAt: { timestampValue: "2026-06-01T10:00:00.000Z" },
    });
    seedSnap("viewed-1", {
      senderId: { stringValue: "u2" },
      createdAt: { timestampValue: "2026-06-01T09:00:00.000Z" },
      r2Key: { stringValue: "uniqsnap/u2/viewed-1.jpg" },
    });
    seedSnap("unviewed-1", {
      senderId: { stringValue: "u2" },
      createdAt: { timestampValue: "2026-06-01T08:00:00.000Z" },
      r2Key: { stringValue: "uniqsnap/u2/unviewed-1.jpg" },
    });
    seedSnap("other-campus", {
      senderId: { stringValue: "u3" },
      universityId: { stringValue: "uni-b" },
      r2Key: { stringValue: "uniqsnap/u3/other-campus.jpg" },
    });
    seedSnap("expired-1", {
      expiresAt: { timestampValue: past() },
    });
    putDoc("uniqsnap_views/viewed-1_u1", {
      snapId: { stringValue: "viewed-1" },
      viewerId: { stringValue: "u1" },
      viewedAt: { timestampValue: new Date().toISOString() },
    });

    for (const path of ["/uniqsnap/feed", "/uniqsnap/inbox"]) {
      const res = await app.request(path, {}, env);
      expect(res.status).toBe(200);
      const data = ((await res.json()) as any).data;
      expect(data.map((item: any) => item.id)).toEqual(["own-1", "viewed-1", "unviewed-1"]);
      expect(data.find((item: any) => item.id === "own-1")).toMatchObject({
        isOwn: true,
        viewedByMe: true,
        windowKey: window.key,
      });
      expect(data.find((item: any) => item.id === "viewed-1").viewedByMe).toBe(true);
      expect(data.find((item: any) => item.id === "unviewed-1").viewedByMe).toBe(false);
      expect(data.every((item: any) => !("r2Key" in item) && !("viewUrl" in item))).toBe(true);
    }
  });
});

describe("UniqSnap per-user view-once", () => {
  it("allows one view per viewer, keeps the snap active, and never deletes media on view-end", async () => {
    seedSnap("story-1");

    const first = await app.request("/uniqsnap/story-1/open", { method: "POST" }, env);
    expect(first.status).toBe(200);
    const firstData = ((await first.json()) as any).data;
    expect(firstData).toMatchObject({ mediaType: "photo", viewingDurationSec: 10 });
    expect(firstData.viewUrl).toBe("https://upload.test/get");
    expect(firstData.sessionId).toBeTruthy();

    const viewDoc = docs.get("uniqsnap_views/story-1_u1")!;
    expect(viewDoc.fields).toMatchObject({
      snapId: { stringValue: "story-1" },
      viewerId: { stringValue: "u1" },
      senderId: { stringValue: "u1" },
      universityId: { stringValue: "uni-a" },
      sessionId: { stringValue: firstData.sessionId },
    });
    expect(docs.get(`snap_view_sessions/${firstData.sessionId}`)!.fields).toMatchObject({
      userId: { stringValue: "u1" },
      recipientId: { stringValue: "u1" },
    });
    expect(docs.get("uniqsnap/story-1")!.fields.status.stringValue).toBe("active");

    const second = await app.request("/uniqsnap/story-1/open", { method: "POST" }, env);
    expect(second.status).toBe(409);
    expect(((await second.json()) as any).error.message).toBe("Already viewed");

    // A different student at the same university gets their own one-time view.
    const other = await app.request("/uniqsnap/story-1/open", {
      method: "POST",
      headers: { "X-Uid": "u2" },
    }, env);
    expect(other.status).toBe(200);
    expect(docs.has("uniqsnap_views/story-1_u2")).toBe(true);

    const ended = await app.request("/uniqsnap/story-1/view-end", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ sessionId: firstData.sessionId }),
    }, env);
    expect(ended.status).toBe(200);
    expect(((await ended.json()) as any).data).toEqual({ id: "story-1", status: "active" });
    expect(docs.get("uniqsnap/story-1")!.fields.status.stringValue).toBe("active");
    expect(docs.get(`snap_view_sessions/${firstData.sessionId}`)!.fields.status.stringValue).toBe("ended");
    expect(deleteObject).not.toHaveBeenCalled();
  });

  it("rejects reports from another university", async () => {
    seedSnap("story-2");
    const allowed = await app.request("/uniqsnap/story-2/report", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Uid": "u2" },
      body: JSON.stringify({ reason: "spam" }),
    }, env);
    expect(allowed.status).toBe(201);
    const report = [...docs.entries()].find(([path]) => path.startsWith("community_reports/"))!;
    expect(report[1].fields.universityId.stringValue).toBe("uni-a");

    const denied = await app.request("/uniqsnap/story-2/report", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Uid": "u3",
        "X-University": "uni-b",
      },
      body: JSON.stringify({ reason: "spam" }),
    }, env);
    expect(denied.status).toBe(403);
  });
});

describe("UniqSnap expiry cleanup", () => {
  it("expires media and removes view/session rows so nothing remains in any section", async () => {
    seedSnap("expired-2", { expiresAt: { timestampValue: past() } });
    putDoc("uniqsnap_views/expired-2_u1", {
      id: { stringValue: "expired-2_u1" },
      snapId: { stringValue: "expired-2" },
      viewerId: { stringValue: "u1" },
    });
    putDoc("snap_view_sessions/session-expired", {
      id: { stringValue: "session-expired" },
      snapId: { stringValue: "expired-2" },
      userId: { stringValue: "u1" },
    });

    await handleScheduled({ cron: "*/5 * * * *" } as any, env as any);

    expect(deleteObject).toHaveBeenCalledWith(env, "ephemeral", "uniqsnap/u1/expired-2.jpg");
    const snap = docs.get("uniqsnap/expired-2")!;
    expect(snap.fields.status.stringValue).toBe("expired");
    expect(snap.fields.deletionStatus.stringValue).toBe("deleted");
    expect(docs.has("uniqsnap_views/expired-2_u1")).toBe(false);
    expect(docs.has("snap_view_sessions/session-expired")).toBe(false);
  });
});

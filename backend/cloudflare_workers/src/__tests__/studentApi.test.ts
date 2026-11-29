import { beforeEach, describe, expect, it, vi } from "vitest";
import { Hono } from "hono";

vi.mock("../services/firestore", () => ({
  privilegedFetch: vi.fn(),
  writeAudit: vi.fn(async () => undefined),
}));

vi.mock("../services/fcm", () => ({
  sendFcm: vi.fn(async () => undefined),
  sendFcmToUser: vi.fn(async () => undefined),
}));

import { privilegedFetch } from "../services/firestore";
import { communityRoutes } from "../routes/community";
import { notificationRoutes } from "../routes/notifications";
import type { Env } from "../types";

const env = { ENVIRONMENT: "test", FIREBASE_PROJECT_ID: "uniqalbi-test" } as Env;
const user = {
  uid: "u1",
  email: "u1@example.com",
  role: "student",
  universityId: "uni-a",
  permissions: [],
  rawToken: "token",
};

const prefix = "projects/uniqalbi-test/databases/(default)/documents/";

function json(body: any, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function firestoreDoc(path: string, fields: Record<string, any>) {
  return { name: `${prefix}${path}`, fields };
}

function makeApp(routes: any, mount: string) {
  const app = new Hono<{ Bindings: Env }>();
  app.use("*", async (c, next) => {
    (c as any).set("user", { ...user, role: c.req.header("X-Role") ?? user.role });
    await next();
  });
  app.onError((err, c) => {
    const e = err as { code?: string; status?: number; message?: string };
    return c.json(
      { error: { code: e.code ?? "INTERNAL", message: e.message ?? "Error" } },
      (e.status ?? 500) as 400,
    );
  });
  app.route(mount, routes);
  return app;
}

const communityApp = makeApp(communityRoutes, "/community");
const notificationApp = makeApp(notificationRoutes, "/notifications");

function communityStore() {
  const docs = new Map<string, any>([
    [
      "community_posts/p1",
      firestoreDoc("community_posts/p1", {
        likeCount: { integerValue: "3" },
        universityId: { stringValue: "uni-a" },
      }),
    ],
  ]);

  const impl = async (_env: Env, path: string, init: RequestInit = {}): Promise<Response> => {
    const method = init.method ?? "GET";
    const cleanPath = path.split("?")[0] ?? "";
    const query = path.split("?")[1] ?? "";

    const params = new URLSearchParams(query);
    const body = init.body ? JSON.parse(String(init.body)) : {};

    if (cleanPath === "community_posts/p1" && method === "GET") {
      return json(docs.get(cleanPath), docs.has(cleanPath) ? 200 : 404);
    }
    if (cleanPath.startsWith("community_posts/") && method === "PATCH") {
      const current = docs.get(cleanPath) ?? firestoreDoc(cleanPath, {});
      docs.set(cleanPath, { ...current, fields: { ...current.fields, ...body.fields } });
      return json(docs.get(cleanPath));
    }
    if (cleanPath.startsWith("community_reactions/")) {
      if (method === "GET") {
        return json(docs.get(cleanPath), docs.has(cleanPath) ? 200 : 404);
      }
      if (method === "DELETE") {
        docs.delete(cleanPath);
        return json({});
      }
      if (method === "PATCH") {
        const current = docs.get(cleanPath) ?? firestoreDoc(cleanPath, {});
        docs.set(cleanPath, { ...current, fields: { ...current.fields, ...body.fields } });
        return json(docs.get(cleanPath));
      }
    }
    if (cleanPath === "community_reactions" && method === "POST" && params.has("documentId")) {
      const id = params.get("documentId")!;
      const stored = firestoreDoc(`community_reactions/${id}`, body.fields);
      docs.set(`community_reactions/${id}`, stored);
      return json(stored, 201);
    }
    return json({ error: "not found" }, 404);
  };

  return { docs, impl };
}

function notificationStore() {
  const legacy = firestoreDoc("notifications/legacy-b", {
    type: { stringValue: "broadcast" },
    title: { stringValue: "Legacy broadcast" },
    body: { stringValue: "Visible to everyone" },
    read: { booleanValue: false },
    createdAt: { timestampValue: "2026-01-01T00:00:00.000Z" },
  });
  const docs = new Map<string, any>([["notifications/legacy-b", legacy]]);

  const impl = async (_env: Env, path: string, init: RequestInit = {}): Promise<Response> => {
    const method = init.method ?? "GET";
    const cleanPath = path.split("?")[0] ?? "";
    const query = path.split("?")[1] ?? "";

    const params = new URLSearchParams(query);
    const body = init.body ? JSON.parse(String(init.body)) : {};

    if (cleanPath === ":runQuery" && method === "POST") {
      const queryBody = body.structuredQuery ?? {};
      const collection = queryBody.from?.[0]?.collectionId;
      if (collection === "users") {
        return json([
          { document: firestoreDoc("users/u2", { role: { stringValue: "student" } }) },
          { document: firestoreDoc("users/u3", { role: { stringValue: "student" } }) },
        ]);
      }
      const isOwnInbox = JSON.stringify(queryBody.where ?? {}).includes("userId");
      if (isOwnInbox) return json([]);
      return json([{ document: legacy }]);
    }
    if (cleanPath === "notifications" && method === "POST" && params.has("documentId")) {
      const id = params.get("documentId")!;
      const stored = firestoreDoc(`notifications/${id}`, body.fields);
      docs.set(`notifications/${id}`, stored);
      return json(stored, 201);
    }
    if (cleanPath === "notification_preferences" && method === "POST" && params.has("documentId")) {
      const id = params.get("documentId")!;
      const stored = firestoreDoc(`notification_preferences/${id}`, body.fields);
      docs.set(`notification_preferences/${id}`, stored);
      return json(stored, 201);
    }
    if (cleanPath.startsWith("notifications/") || cleanPath.startsWith("notification_preferences/")) {
      if (method === "GET") {
        return json(docs.get(cleanPath), docs.has(cleanPath) ? 200 : 404);
      }
      if (method === "PATCH") {
        const current = docs.get(cleanPath) ?? firestoreDoc(cleanPath, {});
        docs.set(cleanPath, { ...current, fields: { ...current.fields, ...body.fields } });
        return json(docs.get(cleanPath));
      }
    }
    return json({ error: "not found" }, 404);
  };

  return { docs, impl };
}

beforeEach(() => {
  vi.clearAllMocks();
});

describe("Student App community reactions", () => {
  it("adds and removes generic reactions without changing the like count", async () => {
    const store = communityStore();
    (privilegedFetch as any).mockImplementation(store.impl);

    const added = await communityApp.request(
      "/community/posts/p1/reactions",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ reaction: "heart", active: true }),
      },
      env,
    );
    expect(added.status).toBe(200);
    expect(((await added.json()) as any).data).toMatchObject({ reaction: "heart", active: true, likeCount: 3 });
    expect(store.docs.get("community_reactions/p1_u1_heart").fields).toMatchObject({
      userId: { stringValue: "u1" },
      type: { stringValue: "heart" },
    });
    expect(store.docs.get("community_posts/p1").fields.likeCount).toEqual({ integerValue: "3" });

    const removed = await communityApp.request(
      "/community/posts/p1/reactions",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ reaction: "heart", active: false }),
      },
      env,
    );
    expect(removed.status).toBe(200);
    expect(((await removed.json()) as any).data.active).toBe(false);
    expect(store.docs.has("community_reactions/p1_u1_heart")).toBe(false);
  });

  it("keeps the legacy like toggle and count", async () => {
    const store = communityStore();
    (privilegedFetch as any).mockImplementation(store.impl);

    const liked = await communityApp.request(
      "/community/posts/p1/like",
      { method: "POST" },
      env,
    );
    expect(((await liked.json()) as any).data).toMatchObject({ liked: true, likeCount: 4 });
    expect(store.docs.has("community_reactions/p1_u1")).toBe(true);

    const unliked = await communityApp.request(
      "/community/posts/p1/like",
      { method: "POST" },
      env,
    );
    expect(((await unliked.json()) as any).data).toMatchObject({ liked: false, likeCount: 3 });
    expect(store.docs.has("community_reactions/p1_u1")).toBe(false);
  });

  it("rejects invalid reaction names", async () => {
    (privilegedFetch as any).mockImplementation(communityStore().impl);
    const res = await communityApp.request(
      "/community/posts/p1/reactions",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ reaction: "not a reaction", active: true }),
      },
      env,
    );
    expect(res.status).toBe(400);
  });
});

describe("Student App notification sync", () => {
  it("returns validated per-user notification preferences with defaults", async () => {
    const store = notificationStore();
    (privilegedFetch as any).mockImplementation(store.impl);

    const initial = await notificationApp.request("/notifications/preferences", {}, env);
    expect(initial.status).toBe(200);
    expect(((await initial.json()) as any).data).toEqual({
      messages: true,
      orders: true,
      community: true,
      system: true,
    });

    const updated = await notificationApp.request(
      "/notifications/preferences",
      {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ community: false }),
      },
      env,
    );
    expect(updated.status).toBe(200);
    expect(((await updated.json()) as any).data).toMatchObject({
      community: false,
      system: true,
    });
    expect(store.docs.get("notification_preferences/u1").fields.community).toEqual({ booleanValue: false });

    const invalid = await notificationApp.request(
      "/notifications/preferences",
      {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ messages: "yes" }),
      },
      env,
    );
    expect(invalid.status).toBe(400);
  });

  it("materialises legacy broadcasts into the caller's inbox", async () => {
    const store = notificationStore();
    (privilegedFetch as any).mockImplementation(store.impl);

    const res = await notificationApp.request("/notifications", {}, env);
    expect(res.status).toBe(200);
    const data = ((await res.json()) as any).data;
    expect(data).toHaveLength(1);
    expect(data[0]).toMatchObject({ id: "u1_legacy-b", userId: "u1", title: "Legacy broadcast" });
    expect(store.docs.get("notifications/u1_legacy-b").fields).toMatchObject({
      sourceNotificationId: { stringValue: "legacy-b" },
    });
  });

  it("marks a legacy broadcast by migrating it instead of editing the global doc", async () => {
    const store = notificationStore();
    (privilegedFetch as any).mockImplementation(store.impl);

    const res = await notificationApp.request(
      "/notifications/legacy-b/read",
      { method: "PATCH" },
      env,
    );
    expect(res.status).toBe(200);
    expect(((await res.json()) as any).data).toMatchObject({ id: "u1_legacy-b", read: true });
    expect(store.docs.get("notifications/u1_legacy-b").fields.read).toEqual({ booleanValue: true });
  });

  it("writes new broadcasts as one owner-readable doc per recipient", async () => {
    const store = notificationStore();
    (privilegedFetch as any).mockImplementation(store.impl);

    const res = await notificationApp.request(
      "/notifications/send",
      {
        method: "POST",
        headers: { "Content-Type": "application/json", "X-Role": "platform_admin" },
        body: JSON.stringify({ title: "Broadcast", body: "Hello everyone" }),
      },
      env,
    );
    expect(res.status).toBe(201);

    const created = [...store.docs.entries()].filter(
      ([path]) => path.startsWith("notifications/") && path !== "notifications/legacy-b",
    );
    expect(created).toHaveLength(2);
    expect(created.map(([, doc]) => doc.fields.userId?.stringValue).sort()).toEqual(["u2", "u3"]);
    expect(created.every(([, doc]) => doc.fields.type?.stringValue === "broadcast")).toBe(true);
  });
});

import { beforeEach, describe, expect, it, vi } from "vitest";
import { Hono } from "hono";

vi.mock("../services/firestore", () => ({
  privilegedFetch: vi.fn(),
  writeAudit: vi.fn(async () => undefined),
}));
vi.mock("../services/firestoreDocs", () => ({
  getDocument: vi.fn(),
  queryDocuments: vi.fn(),
  patchDocument: vi.fn(async () => undefined),
}));

import { privilegedFetch } from "../services/firestore";
import { getDocument, patchDocument, queryDocuments } from "../services/firestoreDocs";
import { communityRoutes } from "../routes/community";
import { userRoutes } from "../routes/users";
import type { Env } from "../types";

const env = { ENVIRONMENT: "test", FIREBASE_PROJECT_ID: "uniqalbi-test" } as Env;
const prefix = "projects/uniqalbi-test/databases/(default)/documents/";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function doc(path: string, fields: Record<string, any>) {
  return { name: `${prefix}${path}`, fields };
}

const app = new Hono<{ Bindings: Env }>();
app.use("*", async (c, next) => {
  (c as any).set("user", {
    uid: "u1",
    email: "u1@example.com",
    role: "student",
    universityId: "uni-a",
    permissions: [],
    rawToken: "token",
  });
  await next();
});
app.onError((err, c) => {
  const e = err as { status?: number; code?: string; message?: string };
  return c.json({ error: { code: e.code ?? "INTERNAL", message: e.message ?? "Error" } }, (e.status ?? 500) as 400);
});
app.route("/community", communityRoutes as any);
app.route("/me", userRoutes as any);

let store: Map<string, any>;

beforeEach(() => {
  vi.clearAllMocks();
  store = new Map<string, any>([
    ["community_posts/p1", doc("community_posts/p1", {
      universityId: { stringValue: "uni-a" },
      commentCount: { integerValue: "0" },
    })],
  ]);
  (privilegedFetch as any).mockImplementation(async (_env: Env, path: string, init: RequestInit = {}) => {
    const method = init.method ?? "GET";
    const cleanPath = path.split("?")[0] ?? "";
    const params = new URLSearchParams(path.split("?")[1] ?? "");
    const body = init.body ? JSON.parse(String(init.body)) : {};
    if (method === "GET" && store.has(cleanPath)) return json(store.get(cleanPath));
    if (method === "POST" && params.has("documentId")) {
      const id = params.get("documentId")!;
      const documentPath = `${cleanPath}/${id}`;
      const stored = doc(documentPath, body.fields ?? {});
      store.set(documentPath, stored);
      return json(stored, 201);
    }
    if (method === "PATCH" && cleanPath.startsWith("community_posts/")) {
      const current = store.get(cleanPath) ?? doc(cleanPath, {});
      store.set(cleanPath, { ...current, fields: { ...current.fields, ...(body.fields ?? {}) } });
      return json(store.get(cleanPath));
    }
    if (method === "PATCH" && cleanPath.startsWith("users/")) return json({});
    return json({ error: "not found" }, 404);
  });
  (getDocument as any).mockResolvedValue({
    id: "u1",
    displayName: "  Ada Lovelace  ",
    photoUrl: "https://img.example.test/ada.png",
  });
  (queryDocuments as any).mockImplementation(async (_env: Env, collection: string) =>
    collection === "community_posts" ? [{ id: "post-1" }] : [{ id: "comment-1" }],
  );
});

describe("community author identity", () => {
  it("stores the resolved author name/photo on posts and ignores client values", async () => {
    const res = await app.request("/community/posts", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        content: "Hello campus",
        scope: "university",
        authorDisplayName: "Hacked Name",
        authorPhotoUrl: "https://evil.example.test/x.png",
      }),
    }, env);
    expect(res.status).toBe(201);
    const id = ((await res.json()) as any).data.id;
    const stored = store.get(`community_posts/${id}`).fields;
    expect(stored.authorDisplayName).toEqual({ stringValue: "Ada Lovelace" });
    expect(stored.authorPhotoUrl).toEqual({ stringValue: "https://img.example.test/ada.png" });
    expect(JSON.stringify(stored)).not.toContain("Hacked Name");
  });

  it("stores the resolved author name/photo on comments", async () => {
    const res = await app.request("/community/posts/p1/comments", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        content: "Nice post",
        authorDisplayName: "Hacked Name",
        authorPhotoUrl: "https://evil.example.test/x.png",
      }),
    }, env);
    expect(res.status).toBe(201);
    const id = ((await res.json()) as any).data.id;
    const stored = store.get(`community_comments/${id}`).fields;
    expect(stored.authorDisplayName).toEqual({ stringValue: "Ada Lovelace" });
    expect(stored.authorPhotoUrl).toEqual({ stringValue: "https://img.example.test/ada.png" });
  });

  it("falls back to Student when the profile has no name", async () => {
    (getDocument as any).mockResolvedValue({ id: "u1", photoUrl: null });
    const res = await app.request("/community/posts", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ content: "Anonymous" }),
    }, env);
    expect(res.status).toBe(201);
    const id = ((await res.json()) as any).data.id;
    expect(store.get(`community_posts/${id}`).fields.authorDisplayName)
      .toEqual({ stringValue: "Student" });
  });
});

describe("profile patch author sync", () => {
  it("propagates displayName/photoUrl to authored posts and comments", async () => {
    const res = await app.request("/me", {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ displayName: "  New Name  ", photoUrl: null }),
    }, env);
    expect(res.status).toBe(200);
    const calls = (patchDocument as any).mock.calls as any[][];
    expect(calls.map((call) => call[1]).sort()).toEqual([
      "community_comments/comment-1",
      "community_posts/post-1",
    ]);
    for (const call of calls) {
      expect(call[2]).toMatchObject({
        authorDisplayName: "New Name",
        authorPhotoUrl: null,
      });
      expect(typeof call[2].updatedAt).toBe("string");
    }
  });
});

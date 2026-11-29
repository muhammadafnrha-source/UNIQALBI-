import { beforeEach, describe, expect, it, vi } from "vitest";
import { Hono } from "hono";

vi.mock("../services/firestore", () => ({
  privilegedFetch: vi.fn(),
  writeAudit: vi.fn(async () => undefined),
  completeDeletionJob: vi.fn(async () => undefined),
}));

import { privilegedFetch } from "../services/firestore";
import { adminRoutes } from "../routes/admin";
import type { Env } from "../types";

const env = { ENVIRONMENT: "test", FIREBASE_PROJECT_ID: "uniqalbi-dev" } as Env;
const app = new Hono<{ Bindings: Env }>();
app.use("*", async (c, next) => {
  (c as any).set("user", {
    uid: "admin-1",
    email: "admin@example.com",
    role: "platform_admin",
    universityId: null,
    permissions: [],
    rawToken: "token",
  });
  await next();
});
app.route("/admin", adminRoutes as any);
app.onError((err, c) => {
  const e = err as { status?: number; message?: string };
  return c.json({ error: { message: e.message ?? "Error" } }, (e.status ?? 500) as 400);
});

describe("admin analytics export pagination", () => {
  beforeEach(() => vi.clearAllMocks());

  it("accepts the cursor query parameter used by the Admin Dashboard", async () => {
    (privilegedFetch as any).mockImplementation(async (_env: Env, path: string) => {
      if (path.includes("pageToken=PAGE2")) {
        return new Response(JSON.stringify({ documents: [{ name: "users/b", fields: {} }] }), { status: 200 });
      }
      return new Response(JSON.stringify({
        documents: [{ name: "users/a", fields: {} }],
        nextPageToken: "PAGE2",
      }), { status: 200 });
    });

    const first = await app.request("/admin/analytics/export/users", {}, env);
    expect(first.status).toBe(200);
    const firstBody = (await first.json()) as any;
    expect(firstBody.nextCursor).toBe("PAGE2");
    expect(firstBody.data[0].id).toBe("a");

    const second = await app.request("/admin/analytics/export/users?cursor=PAGE2", {}, env);
    expect(second.status).toBe(200);
    const secondBody = (await second.json()) as any;
    expect(secondBody.nextCursor).toBeNull();
    expect(secondBody.data[0].id).toBe("b");

    expect((privilegedFetch as any).mock.calls.map((call: any[]) => call[1])).toEqual([
      expect.stringContaining("users?pageSize=1000"),
      expect.stringContaining("users?pageSize=1000&pageToken=PAGE2"),
    ]);
  });
});

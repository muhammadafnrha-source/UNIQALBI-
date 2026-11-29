import { describe, expect, it, vi } from "vitest";
import { Hono } from "hono";

const presignPutMock = vi.hoisted(() => vi.fn(async () => "https://r2.example.test/put?sig=abc"));
vi.mock("../security/r2", async (importOriginal) => {
  const actual = await importOriginal<typeof import("../security/r2")>();
  return { ...actual, presignPut: presignPutMock };
});

import { publicObjectUrl, r2BucketName } from "../security/r2";
import { storageRoutes } from "../routes/storage";
import type { Env } from "../types";

const uuid = "123e4567-e89b-12d3-a456-426614174000";

describe("deterministic public object URLs", () => {
  it("uses configured S3 bucket names with dev fallbacks", () => {
    expect(r2BucketName({} as Env, "public")).toBe("uniqalbi-public-assets-dev");
    expect(r2BucketName({ R2_EPHEMERAL_BUCKET: "uniqalbi-ephemeral-prod" } as Env, "ephemeral"))
      .toBe("uniqalbi-ephemeral-prod");
  });

  it("uses a configured CDN base for public and community buckets", () => {
    const env = {
      ENVIRONMENT: "test", FIREBASE_PROJECT_ID: "uniqalbi-dev",
      PUBLIC_ASSETS_BASE_URL: "https://cdn.example.test/",
      COMMUNITY_MEDIA_BASE_URL: "https://cdn.example.test/community",
    } as Env;
    expect(publicObjectUrl(env, "public", `products/u1/${uuid}.png`)).toBe(
      `https://cdn.example.test/products/u1/${uuid}.png`,
    );
    expect(publicObjectUrl(env, "community", `community/uni-a/u1/${uuid}.jpg`)).toBe(
      `https://cdn.example.test/community/community/uni-a/u1/${uuid}.jpg`,
    );
  });

  it("falls back to the Worker media route when no CDN is configured", () => {
    const env = { ENVIRONMENT: "test", FIREBASE_PROJECT_ID: "uniqalbi-dev" } as Env;
    expect(publicObjectUrl(env, "public", `products/u1/${uuid}.png`, "https://api.example.test/api/storage/upload-auth"))
      .toBe(`https://api.example.test/media/public/products/u1/${uuid}.png`);
    expect(publicObjectUrl(env, "community", `community/uni-a/u1/${uuid}.jpg`, "https://api.example.test/api/storage/upload-auth"))
      .toBe(`https://api.example.test/media/community/community/uni-a/u1/${uuid}.jpg`);
    expect(publicObjectUrl(env, "private", `products/u1/${uuid}.png`, "https://api.example.test/x")).toBeNull();
  });
});

describe("POST /api/storage/upload-auth", () => {
  const env = {
    ENVIRONMENT: "test",
    FIREBASE_PROJECT_ID: "uniqalbi-dev",
    PUBLIC_ASSETS_BASE_URL: "https://cdn.example.test",
  } as Env;
  const app = new Hono<{ Bindings: Env }>();
  app.use("*", async (c, next) => {
    (c as any).set("user", {
      uid: "u1", email: "u@example.com", role: "provider", universityId: "uni-a",
      permissions: [], rawToken: "token",
    });
    await next();
  });
  app.onError((err, c) => {
    const e = err as { status?: number; code?: string; message?: string };
    return c.json({ error: { code: e.code ?? "INTERNAL_ERROR", message: e.message ?? "Error" } }, (e.status ?? 500) as 400);
  });
  app.route("/storage", storageRoutes as any);

  it("returns uploadUrl and publicUrl for products/{uid}/ keys", async () => {
    const res = await app.request(
      "/storage/upload-auth",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          bucket: "public", key: `products/u1/${uuid}.png`,
          contentType: "image/png", sizeBytes: 1024,
        }),
      },
      env,
    );
    expect(res.status).toBe(200);
    const body = (await res.json()) as any;
    expect(body.data).toMatchObject({
      key: `products/u1/${uuid}.png`,
      bucket: "public",
      uploadUrl: "https://r2.example.test/put?sig=abc",
      publicUrl: `https://cdn.example.test/products/u1/${uuid}.png`,
    });
  });

  it("rejects a products/ key for a different uid", async () => {
    const res = await app.request(
      "/storage/upload-auth",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          bucket: "public", key: `products/u2/${uuid}.png`,
          contentType: "image/png", sizeBytes: 1024,
        }),
      },
      env,
    );
    expect(res.status).toBe(400);
  });
});

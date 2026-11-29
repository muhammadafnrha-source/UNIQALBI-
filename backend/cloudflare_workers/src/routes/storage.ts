// src/routes/storage.ts
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import { presignPut, presignGet, deleteObject } from "../security/r2";

export const storageRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

const uploadAuthSchema = z.object({
  bucket: z.enum(["public", "private", "community"]),
  key: z.string().min(1).max(500),
  contentType: z.string(),
  sizeBytes: z.number().int().positive(),
});

storageRoutes.post("/upload-auth", async (c) => {
  const user = c.get("user");
  const body = await c.req.json();
  const parsed = uploadAuthSchema.safeParse(body);
  if (!parsed.success) throw Errors.validation("Invalid request", parsed.error.flatten());
  const d = parsed.data;

  // Size limits by bucket
  const maxBytes = d.bucket === "public" ? 10 * 1024 * 1024 : 25 * 1024 * 1024;
  if (d.sizeBytes > maxBytes) throw Errors.validation("File too large");

  const url = await presignPut(c.env, d.bucket, d.key, d.contentType, 300);
  return c.json({ data: { uploadUrl: url, key: d.key, bucket: d.bucket, expiresIn: 300 } });
});

storageRoutes.get("/signed-url", async (c) => {
  const bucket = c.req.query("bucket") as "public" | "private" | "community" | "ephemeral";
  const key = c.req.query("key");
  if (!bucket || !key) throw Errors.validation("bucket and key required");
  // Private/ephemeral require auth (already authed); public can be direct but still signed for uniformity
  const url = await presignGet(c.env, bucket, key, 120);
  return c.json({ data: { url, expiresIn: 120 } });
});

storageRoutes.delete("/:bucket/:key{.+}", async (c) => {
  const user = c.get("user");
  const bucket = c.req.param("bucket") as "public" | "private" | "community" | "ephemeral";
  const key = c.req.param("key");
  // Ownership checks omitted for brevity; implement per resource
  if (user.role !== "super_admin" && user.role !== "platform_admin") {
    // allow owner deletion only if key contains uid
    if (!key.includes(user.uid)) throw Errors.forbidden();
  }
  await deleteObject(c.env, bucket, key);
  return c.json({ data: { deleted: true } });
});

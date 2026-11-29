// src/routes/storage.ts
// Upload authorization is strict: keys must encode the authenticated uid (and
// university for community media), and the bucket is derived from the prefix.
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import {
  presignPut,
  presignGet,
  deleteObject,
  publicObjectUrl,
  type R2BucketName,
} from "../security/r2";
import { parseUploadKey, validateUploadKey } from "../security/uploadKeys";

export const storageRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

const uploadAuthSchema = z.object({
  // The provider dashboard sends "bucket": "public"; the Worker never trusts
  // it for routing, but rejects a mismatched value as a client-side typo.
  bucket: z.enum(["public", "private", "community", "ephemeral"]).optional(),
  key: z.string().min(1).max(500),
  contentType: z.string(),
  sizeBytes: z.number().int().positive(),
});

storageRoutes.post("/upload-auth", async (c) => {
  const user = c.get("user");
  const parsed = uploadAuthSchema.safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid request", parsed.error.flatten());
  const d = parsed.data;
  // Explicit products/{uid}/ ownership check (uploadKeys enforces the same uid).
  if (d.key.startsWith("products/") && !d.key.startsWith(`products/${user.uid}/`)) {
    throw Errors.validation("products/ keys must belong to the signed-in user");
  }
  let validated;
  try {
    validated = validateUploadKey({
      key: d.key,
      uid: user.uid,
      universityId: user.universityId,
      contentType: d.contentType,
      sizeBytes: d.sizeBytes,
    });
  } catch (error) {
    throw Errors.validation(error instanceof Error ? error.message : "Invalid upload key");
  }
  if (d.bucket && d.bucket !== (validated.bucket as R2BucketName)) {
    throw Errors.validation("Bucket does not match the upload key prefix");
  }
  const url = await presignPut(c.env, validated.bucket, d.key, d.contentType, 300);
  // Stable, non-expiring URL for browser rendering. Null for private/ephemeral.
  const publicUrl = publicObjectUrl(c.env, validated.bucket, d.key, c.req.url);
  return c.json({
    data: {
      uploadUrl: url,
      key: d.key,
      bucket: validated.bucket,
      publicUrl,
      expiresIn: 300,
    },
  });
});

storageRoutes.get("/signed-url", async (c) => {
  const user = c.get("user");
  const key = c.req.query("key");
  if (!key) throw Errors.validation("key required");
  const parsed = parseUploadKey(key);
  if (!parsed || parsed.uid !== user.uid) throw Errors.forbidden("Invalid key for this user");
  if (parsed.universityId && parsed.universityId !== user.universityId) {
    throw Errors.forbidden("Invalid key for this university");
  }
  const bucket = c.req.query("bucket");
  if (bucket && bucket !== parsed.bucket) throw Errors.validation("Bucket does not match key prefix");
  const url = await presignGet(c.env, parsed.bucket, key, 120);
  return c.json({ data: { url, bucket: parsed.bucket, expiresIn: 120 } });
});

storageRoutes.delete("/:bucket/:key{.+}", async (c) => {
  const user = c.get("user");
  const key = c.req.param("key");
  const parsed = parseUploadKey(key);
  if (!parsed) throw Errors.forbidden("Invalid key");
  if (user.role !== "super_admin" && user.role !== "platform_admin") {
    if (parsed.uid !== user.uid) throw Errors.forbidden();
    if (parsed.universityId && parsed.universityId !== user.universityId) throw Errors.forbidden();
  }
  const bucket = c.req.param("bucket");
  if (bucket && bucket !== parsed.bucket) throw Errors.validation("Bucket does not match key prefix");
  await deleteObject(c.env, parsed.bucket, key);
  return c.json({ data: { deleted: true } });
});

// src/security/r2.ts
import { S3Client, PutObjectCommand, GetObjectCommand, DeleteObjectCommand } from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import type { Env } from "../types";

export type R2BucketName = "public" | "private" | "community" | "ephemeral";

const BUCKET_MAP: Record<R2BucketName, (e: Env) => R2Bucket> = {
  public: (e) => e.PUBLIC_ASSETS,
  private: (e) => e.PRIVATE_ASSETS,
  community: (e) => e.COMMUNITY_MEDIA,
  ephemeral: (e) => e.EPHEMERAL_MEDIA,
};

export function r2Bucket(env: Env, name: R2BucketName): R2Bucket {
  return BUCKET_MAP[name](env);
}

/**
 * Deterministic public URL for an object in a publicly readable bucket.
 * Private/ephemeral objects must use `presignGet` instead.
 * With no configured CDN base the Worker's own /media route serves the object,
 * so the returned URL is stable and does not depend on signature expiry.
 */
export function publicObjectUrl(
  env: Env,
  bucket: R2BucketName,
  key: string,
  requestUrl?: string,
): string | null {
  if (bucket !== "public" && bucket !== "community") return null;
  const encodedKey = key.split("/").map(encodeURIComponent).join("/");
  const configured = bucket === "public"
    ? env.PUBLIC_ASSETS_BASE_URL
    : env.COMMUNITY_MEDIA_BASE_URL;
  const base = configured?.trim().replace(/\/+$/, "");
  if (base) return `${base}/${encodedKey}`;
  if (!requestUrl) return null;
  return `${new URL(requestUrl).origin}/media/${bucket}/${encodedKey}`;
}

function s3Client(env: Env): S3Client {
  return new S3Client({
    region: "auto",
    endpoint: `https://${env.R2_ACCOUNT_ID}.r2.cloudflarestorage.com`,
    credentials: {
      accessKeyId: env.R2_ACCESS_KEY_ID ?? "",
      secretAccessKey: env.R2_SECRET_ACCESS_KEY ?? "",
    },
  });
}

/** Dev fallbacks keep local `wrangler dev` working; deployed envs set real names. */
export function r2BucketName(env: Env, bucket: R2BucketName): string {
  switch (bucket) {
    case "public":
      return env.R2_PUBLIC_BUCKET ?? "uniqalbi-public-assets-dev";
    case "private":
      return env.R2_PRIVATE_BUCKET ?? "uniqalbi-private-assets-dev";
    case "community":
      return env.R2_COMMUNITY_BUCKET ?? "uniqalbi-community-media-dev";
    case "ephemeral":
      return env.R2_EPHEMERAL_BUCKET ?? "uniqalbi-ephemeral-media-dev";
  }
}

export async function presignPut(
  env: Env,
  bucket: R2BucketName,
  key: string,
  contentType: string,
  expiresIn = 300,
): Promise<string> {
  const client = s3Client(env);
  const cmd = new PutObjectCommand({
    Bucket: r2BucketName(env, bucket),
    Key: key,
    ContentType: contentType,
  });
  return getSignedUrl(client, cmd, { expiresIn });
}

export async function presignGet(
  env: Env,
  bucket: R2BucketName,
  key: string,
  expiresIn = 120,
): Promise<string> {
  const client = s3Client(env);
  const cmd = new GetObjectCommand({
    Bucket: r2BucketName(env, bucket),
    Key: key,
  });
  return getSignedUrl(client, cmd, { expiresIn });
}

export async function deleteObject(env: Env, bucket: R2BucketName, key: string): Promise<void> {
  const b = r2Bucket(env, bucket);
  await b.delete(key);
  // also attempt via s3 for consistency (no-op if already gone)
  try {
    const client = s3Client(env);
    await client.send(new DeleteObjectCommand({ Bucket: r2BucketName(env, bucket), Key: key }));
  } catch {
    /* ignore */
  }
}

export async function objectExists(env: Env, bucket: R2BucketName, key: string): Promise<boolean> {
  const b = r2Bucket(env, bucket);
  const obj = await b.head(key);
  return obj !== null;
}

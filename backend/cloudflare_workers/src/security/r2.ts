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

const R2_BUCKET_NAMES: Record<R2BucketName, string> = {
  public: "uniqalbi-public-assets-dev",
  private: "uniqalbi-private-assets-dev",
  community: "uniqalbi-community-media-dev",
  ephemeral: "uniqalbi-ephemeral-media-dev",
};

export async function presignPut(
  env: Env,
  bucket: R2BucketName,
  key: string,
  contentType: string,
  expiresIn = 300,
): Promise<string> {
  const client = s3Client(env);
  const cmd = new PutObjectCommand({
    Bucket: R2_BUCKET_NAMES[bucket],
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
    Bucket: R2_BUCKET_NAMES[bucket],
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
    await client.send(new DeleteObjectCommand({ Bucket: R2_BUCKET_NAMES[bucket], Key: key }));
  } catch {
    /* ignore */
  }
}

export async function objectExists(env: Env, bucket: R2BucketName, key: string): Promise<boolean> {
  const b = r2Bucket(env, bucket);
  const obj = await b.head(key);
  return obj !== null;
}

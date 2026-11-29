// Public object serving for keys that upload-auth advertises as public URLs.
// Only strict prefixes from parseUploadKey are served, so arbitrary R2 objects
// (private/ephemeral) can never be reached through this route.
import { Hono } from "hono";
import type { Env } from "../types";
import { parseUploadKey } from "../security/uploadKeys";
import { r2Bucket } from "../security/r2";

export const mediaRoutes = new Hono<{ Bindings: Env }>();

mediaRoutes.get("/:bucket/:key{.+}", async (c) => {
  const bucket = c.req.param("bucket");
  if (bucket !== "public" && bucket !== "community") return c.notFound();
  let key: string;
  try {
    key = decodeURIComponent(c.req.param("key"));
  } catch {
    return c.notFound();
  }
  const parsed = parseUploadKey(key);
  if (!parsed || parsed.bucket !== bucket) return c.notFound();

  const object = await r2Bucket(c.env, bucket).get(key);
  if (!object) return c.notFound();
  const headers = new Headers();
  headers.set("Content-Type", parsed.mimeType);
  headers.set("Cache-Control", "public, max-age=31536000, immutable");
  headers.set("X-Content-Type-Options", "nosniff");
  if (object.etag) headers.set("ETag", `"${object.etag}"`);
  return new Response(object.body, { status: 200, headers });
});

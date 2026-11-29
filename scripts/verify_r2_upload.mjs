#!/usr/bin/env node
// Browser-like check of Worker-issued presigned PUTs against live R2 CORS.
import { readFile } from "node:fs/promises";

const API = process.env.API_BASE_URL || "https://uniqalbi-api.uniqalbi.workers.dev";
const UID = process.env.ADMIN_UID || "oQc5p7RGCSNOAmGelMkqeQZzWUy2";
const WEB_KEY = process.env.FIREBASE_WEB_API_KEY || "AIzaSyANI_AuvMK1ONgYqqJG6kEWHco8MK5C10A";
const KEY_PATH = process.env.SERVICE_ACCOUNT_KEY || "service-account-key.json";
const ORIGIN = process.env.TEST_ORIGIN || "https://uniqalbi-admin-dev.web.app";

const fail = [];
const check = (ok, name, detail = "") => {
  console.log(`${ok ? "PASS" : "FAIL"} ${name}${detail ? ` — ${detail}` : ""}`);
  if (!ok) fail.push(name);
};
const b64url = (value) =>
  Buffer.from(value).toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

async function idTokenForAdmin() {
  const raw = await readFile(KEY_PATH, "utf8");
  const sa = JSON.parse(raw.replace(/^\uFEFF/, ""));
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const payload = b64url(JSON.stringify({
    iss: sa.client_email,
    sub: sa.client_email,
    aud: "https://identitytoolkit.googleapis.com/google.identity.identitytoolkit.v1.IdentityToolkit",
    iat: now,
    exp: now + 3600,
    uid: UID,
    claims: { role: "super_admin", universityId: null },
  }));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, "").replace(/\s/g, "");
  const key = await crypto.subtle.importKey(
    "pkcs8", Buffer.from(pem, "base64"),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"],
  );
  const sig = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${header}.${payload}`),
  );
  const token = `${header}.${payload}.${Buffer.from(sig).toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")}`;
  const res = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=${WEB_KEY}`,
    { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ token, returnSecureToken: true }) },
  );
  if (!res.ok) throw new Error(`Custom token exchange failed: ${res.status}`);
  return (await res.json()).idToken;
}

async function main() {
  const idToken = await idTokenForAdmin();
  const key = `banners/${UID}/${crypto.randomUUID()}.jpg`;
  const authRes = await fetch(`${API}/api/storage/upload-auth`, {
    method: "POST",
    headers: { "Content-Type": "application/json", Authorization: `Bearer ${idToken}` },
    body: JSON.stringify({ key, contentType: "image/jpeg", sizeBytes: 4, bucket: "public" }),
  });
  const authBody = await authRes.json();
  check(authRes.status === 200 && !!authBody.data?.uploadUrl, "Worker issues presigned PUT", `status ${authRes.status}`);
  if (!authBody.data?.uploadUrl) return;
  const uploadUrl = authBody.data.uploadUrl;

  const preflight = await fetch(uploadUrl, {
    method: "OPTIONS",
    headers: {
      Origin: ORIGIN,
      "Access-Control-Request-Method": "PUT",
      "Access-Control-Request-Headers": "content-type",
    },
  });
  check(
    preflight.status === 200 || preflight.status === 204,
    "R2 presigned PUT preflight succeeds",
    `status ${preflight.status}`,
  );
  check(
    preflight.headers.get("access-control-allow-origin") === ORIGIN,
    "R2 echoes the Firebase Hosting origin",
    `allow-origin ${preflight.headers.get("access-control-allow-origin") ?? "none"}`,
  );

  const put = await fetch(uploadUrl, {
    method: "PUT",
    headers: { Origin: ORIGIN, "Content-Type": "image/jpeg" },
    body: new Uint8Array([0xff, 0xd8, 0xff, 0xd9]),
  });
  check(
    put.status === 200 && put.headers.get("access-control-allow-origin") === ORIGIN,
    "Browser-like PUT succeeds with CORS",
    `status ${put.status}`,
  );

  const publicUrl = authBody.data.publicUrl ?? `${API}/media/public/${key}`;
  const read = await fetch(publicUrl);
  check(read.status === 200, "Uploaded object is readable", `status ${read.status}`);

  const del = await fetch(`${API}/api/storage/public/${encodeURIComponent(key)}`, {
    method: "DELETE",
    headers: { Authorization: `Bearer ${idToken}` },
  });
  check(del.status === 200, "Test object removed", `status ${del.status}`);
}

await main();
if (fail.length) process.exitCode = 1;

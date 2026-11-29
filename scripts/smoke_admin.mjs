#!/usr/bin/env node
// Authenticated smoke test for audited admin endpoints. Credentials are read
// from environment/local service account and are never printed.
import { readFile } from "node:fs/promises";

const API = process.env.API_BASE_URL || "https://uniqalbi-api.uniqalbi.workers.dev";
const UID = process.env.ADMIN_UID || "oQc5p7RGCSNOAmGelMkqeQZzWUy2";
const WEB_KEY = process.env.FIREBASE_WEB_API_KEY || "AIzaSyANI_AuvMK1ONgYqqJG6kEWHco8MK5C10A";
const KEY_PATH = process.env.SERVICE_ACCOUNT_KEY || "service-account-key.json";

const b64url = (value) => Buffer.from(value).toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

async function customToken(serviceAccount) {
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const payload = b64url(JSON.stringify({
    iss: serviceAccount.client_email,
    sub: serviceAccount.client_email,
    aud: "https://identitytoolkit.googleapis.com/google.identity.identitytoolkit.v1.IdentityToolkit",
    iat: now,
    exp: now + 3600,
    uid: UID,
    claims: { role: "super_admin", universityId: null },
  }));
  const pem = serviceAccount.private_key.replace(/-----[^-]+-----/g, "").replace(/\s/g, "");
  const key = await crypto.subtle.importKey("pkcs8", Buffer.from(pem, "base64"), { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${header}.${payload}`));
  return `${header}.${payload}.${Buffer.from(sig).toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")}`;
}

async function getIdToken(serviceAccount) {
  const token = await customToken(serviceAccount);
  const res = await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=${WEB_KEY}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ token, returnSecureToken: true }),
  });
  if (!res.ok) throw new Error(`Custom token exchange failed: ${res.status} ${await res.text()}`);
  return (await res.json()).idToken;
}

async function main() {
  const raw = await readFile(KEY_PATH, "utf8");
  const serviceAccount = JSON.parse(raw.replace(/^\uFEFF/, ""));
  const idToken = await getIdToken(serviceAccount);

  const endpoints = [
    "/admin/analytics/summary",
    "/admin/pricing",
    "/admin/food/orders",
    "/admin/uniqsnap/usage",
    "/admin/audit-logs",
    "/admin/banners",
    "/admin/announcements",
    "/admin/providers",
    "/admin/listings",
    "/api/notifications/admin/history",
  ];

  let failed = 0;
  for (const path of endpoints) {
    const res = await fetch(`${API}${path}`, { headers: { Authorization: `Bearer ${idToken}` } });
    const text = await res.text();
    const ok = res.ok;
    if (!ok) failed++;
    console.log(`${ok ? "PASS" : "FAIL"} ${path} — ${res.status}${ok ? "" : ` ${text.slice(0, 200)}`}`);
  }
  if (failed) process.exit(1);
}

main().catch((error) => {
  console.error(error.message);
  process.exit(1);
});

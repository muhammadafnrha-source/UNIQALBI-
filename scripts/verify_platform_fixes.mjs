#!/usr/bin/env node
// Live checks for the fixes added after the first deployment pass:
//   - Admin analytics export accepts the Dashboard's `cursor` parameter.
//   - Student account deletion requests are a real Admin moderation queue.
import { readFile } from "node:fs/promises";

const API = process.env.API_BASE_URL || "https://uniqalbi-api.uniqalbi.workers.dev";
const UID = process.env.ADMIN_UID || "oQc5p7RGCSNOAmGelMkqeQZzWUy2";
const WEB_KEY = process.env.FIREBASE_WEB_API_KEY || "AIzaSyANI_AuvMK1ONgYqqJG6kEWHco8MK5C10A";
const KEY_PATH = process.env.SERVICE_ACCOUNT_KEY || "service-account-key.json";

const failures = [];
const check = (ok, name, detail = "") => {
  console.log(`${ok ? "PASS" : "FAIL"} ${name}${detail ? ` — ${detail}` : ""}`);
  if (!ok) failures.push(name);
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

async function api(path, idToken, init = {}) {
  let lastError;
  for (let attempt = 0; attempt < 3; attempt++) {
    try {
      const res = await fetch(`${API}${path}`, {
        ...init,
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${idToken}`, ...(init.headers ?? {}) },
      });
      const text = await res.text();
      let body;
      try { body = JSON.parse(text); } catch { body = text; }
      return { status: res.status, body };
    } catch (error) {
      lastError = error;
      if (attempt < 2) await new Promise((resolve) => setTimeout(resolve, 500 * (attempt + 1)));
    }
  }
  throw lastError;
}

async function main() {
  const idToken = await idTokenForAdmin();

  // 1. Analytics cursor round-trip.
  const page1 = await api("/admin/analytics/export/users?limit=1", idToken);
  const cursor = page1.body?.nextCursor;
  const firstId = page1.body?.data?.[0]?.id;
  check(page1.status === 200 && !!cursor && !!firstId, "Analytics export returns a cursor", `status ${page1.status}`);
  if (cursor) {
    const page2 = await api(`/admin/analytics/export/users?limit=1&cursor=${encodeURIComponent(cursor)}`, idToken);
    const secondId = page2.body?.data?.[0]?.id;
    check(
      page2.status === 200 && !!secondId && secondId !== firstId,
      "Analytics cursor advances instead of repeating page 1",
      `${firstId} -> ${secondId}`,
    );
  }

  // 2. Deletion request -> Admin moderation queue -> dismiss (no Auth disable).
  const created = await api("/api/me/delete-request", idToken, { method: "POST", body: "{}" });
  const requestId = created.body?.data?.id;
  check(created.status === 202 && !!requestId, "Student deletion request is accepted", `status ${created.status}`);
  if (requestId) {
    const queue = await api("/admin/moderation/deletions?status=pending", idToken);
    const listed = Array.isArray(queue.body?.data)
      && queue.body.data.some((row) => row.id === requestId || row.targetId === UID);
    check(queue.status === 200 && listed, "Deletion request appears in Admin moderation queue", `status ${queue.status}`);

    const dismissed = await api(`/admin/moderation/deletions/${encodeURIComponent(requestId)}`, idToken, {
      method: "PATCH",
      body: JSON.stringify({ status: "dismissed", notes: "Live verification; no account changed" }),
    });
    check(dismissed.status === 200, "Deletion request can be resolved", `status ${dismissed.status}`);
  }
}

await main();
if (failures.length) process.exitCode = 1;

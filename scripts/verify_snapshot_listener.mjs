#!/usr/bin/env node
// Live proof of Firestore realtime delivery using an actual onSnapshot listener.
// The listener is attached BEFORE the Admin write; no refresh, HTTP polling,
// cache TTL or app restart is used. The timeout only bounds a failed assertion.
import { readFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";

const require = createRequire(import.meta.url);
const firebaseApp = require(resolve("firebase/tests/node_modules/firebase/app/dist/index.cjs.js"));
const firebaseFirestore = require(resolve("firebase/tests/node_modules/firebase/firestore/dist/index.cjs.js"));
const { deleteApp } = firebaseApp;

const API = process.env.API_BASE_URL || "https://uniqalbi-api.uniqalbi.workers.dev";
const PROJECT = process.env.FIREBASE_PROJECT_ID || "uniqalbi-dev";
const UID = process.env.ADMIN_UID || "oQc5p7RGCSNOAmGelMkqeQZzWUy2";
const WEB_KEY = process.env.FIREBASE_WEB_API_KEY || "AIzaSyANI_AuvMK1ONgYqqJG6kEWHco8MK5C10A";
const KEY_PATH = process.env.SERVICE_ACCOUNT_KEY || "service-account-key.json";
const TARGET = `[listener check] ${Date.now()}`;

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
    "pkcs8",
    Buffer.from(pem, "base64"),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(`${header}.${payload}`),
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
  const cleanupId = process.env.CLEANUP_ANNOUNCEMENT_ID;
  if (cleanupId) {
    const token = await idTokenForAdmin();
    const del = await api(`/admin/announcements/${encodeURIComponent(cleanupId)}`, token, { method: "DELETE" });
    console.log(`${del.status === 200 ? "PASS" : "FAIL"} Cleanup announcement — status ${del.status}`);
  }

  const app = firebaseApp.initializeApp({ apiKey: WEB_KEY, projectId: PROJECT });
  const db = firebaseFirestore.getFirestore(app);
  const query = firebaseFirestore.query(
    firebaseFirestore.collection(db, "announcements"),
    firebaseFirestore.where("status", "==", "published"),
  );

  let initialSnapshotSeen = false;
  let resolveInitial;
  let resolveTarget;
  const initialSnapshot = new Promise((resolve) => { resolveInitial = resolve; });
  const targetSeen = new Promise((resolve) => { resolveTarget = resolve; });
  const started = Date.now();

  // Listener first. The Admin write below has no knowledge of this process.
  const unsubscribe = firebaseFirestore.onSnapshot(
    query,
    (snapshot) => {
      if (!initialSnapshotSeen) {
        initialSnapshotSeen = true;
        console.log(`PASS onSnapshot initial snapshot — ${snapshot.size} published announcement(s)`);
        resolveInitial();
        return;
      }
      const match = snapshot.docs.find((doc) => doc.data()?.title === TARGET);
      if (match) resolveTarget({ id: match.id, at: Date.now() });
    },
    (error) => {
      console.error(`FAIL onSnapshot error — ${error?.message ?? error}`);
      process.exitCode = 1;
      resolveTarget(null);
    },
  );

  try {
    await Promise.race([
      initialSnapshot,
      new Promise((_, reject) => setTimeout(() => reject(new Error("Initial snapshot timed out")), 20000)),
    ]);

    const idToken = await idTokenForAdmin();
    const write = await api("/admin/announcements", idToken, {
      method: "POST",
      body: JSON.stringify({
        title: TARGET,
        body: "Live onSnapshot listener verification",
        universityIds: [],
        status: "published",
      }),
    });
    if (write.status !== 201 || typeof write.body?.data?.id !== "string") {
      throw new Error(`Admin publish failed: ${write.status}`);
    }
    const id = write.body.data.id;

    const delivered = await Promise.race([
      targetSeen,
      new Promise((_, reject) => setTimeout(() => reject(new Error("No listener delivery within 20s")), 20000)),
    ]);
    if (!delivered || delivered.id !== id) throw new Error("Listener did not deliver the new document");
    console.log(`PASS onSnapshot delivered new document — id ${delivered.id} in ${delivered.at - started}ms after attach`);

    const del = await api(`/admin/announcements/${encodeURIComponent(id)}`, idToken, { method: "DELETE" });
    console.log(`${del.status === 200 ? "PASS" : "FAIL"} Test announcement removed — status ${del.status}`);
    if (del.status !== 200) process.exitCode = 1;
  } catch (error) {
    console.error(`FAIL ${error?.message ?? error}`);
    process.exitCode = 1;
  } finally {
    unsubscribe();
    await deleteApp(app);
  }
}

await main();

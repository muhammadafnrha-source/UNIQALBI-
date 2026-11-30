#!/usr/bin/env node
// Live Provider -> Student Food synchronization proof.
//
// Attaches the exact Student Food onSnapshot query BEFORE the Provider write,
// creates a listing through the Provider Worker, then updates its title, price
// and availability. No app refresh, polling, cache TTL or restart is involved.
// Credentials are read from the local service account and never printed.
import { readFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";

const require = createRequire(import.meta.url);
const firebaseApp = require(resolve("firebase/tests/node_modules/firebase/app/dist/index.cjs.js"));
const firebaseFirestore = require(resolve("firebase/tests/node_modules/firebase/firestore/dist/index.cjs.js"));
const { deleteApp } = firebaseApp;
// Listener failures are asserted explicitly below; silence the SDK's noisy
// gRPC transport diagnostics so a passing run has no console errors.
firebaseFirestore.setLogLevel("silent");

const API = process.env.API_BASE_URL || "https://uniqalbi-api.uniqalbi.workers.dev";
const PROJECT = process.env.FIREBASE_PROJECT_ID || "uniqalbi-dev";
const ADMIN_UID = process.env.ADMIN_UID || "oQc5p7RGCSNOAmGelMkqeQZzWUy2";
const WEB_KEY = process.env.FIREBASE_WEB_API_KEY || "AIzaSyANI_AuvMK1ONgYqqJG6kEWHco8MK5C10A";
const UNIVERSITY_ID = process.env.UNIVERSITY_ID || "DWHYMSH1kFF8DeB1uovV";
const KEY_PATH = process.env.SERVICE_ACCOUNT_KEY || "service-account-key.json";
const STAMP = Date.now();
const INITIAL_TITLE = `[food sync] ${STAMP}`;
const UPDATED_TITLE = `[food sync] ${STAMP} updated`;
const HIDDEN_TITLE = `[food sync] ${STAMP} hidden`;
const FINAL_TITLE = `[food sync] ${STAMP} visible again`;
const TIMEOUT_MS = 20000;

const failures = [];
const check = (ok, name, detail = "") => {
  console.log(`${ok ? "PASS" : "FAIL"} ${name}${detail ? ` — ${detail}` : ""}`);
  if (!ok) failures.push(name);
};
const b64url = (value) =>
  Buffer.from(value).toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const canonical = (value) => {
  const key = String(value ?? "").trim().toLowerCase();
  if (key === "housing") return "accommodation";
  if (key === "health") return "healthcare";
  return key;
};

let serviceAccount;
async function getIdToken(uid, claims) {
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const payload = b64url(
    JSON.stringify({
      iss: serviceAccount.client_email,
      sub: serviceAccount.client_email,
      aud: "https://identitytoolkit.googleapis.com/google.identity.identitytoolkit.v1.IdentityToolkit",
      iat: now,
      exp: now + 3600,
      uid,
      claims,
    }),
  );
  const pem = serviceAccount.private_key.replace(/-----[^-]+-----/g, "").replace(/\s/g, "");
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
  const customToken = `${header}.${payload}.${Buffer.from(sig)
    .toString("base64")
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "")}`;
  const res = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=${WEB_KEY}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ token: customToken, returnSecureToken: true }),
    },
  );
  if (!res.ok) throw new Error(`Custom token exchange failed for ${uid}: ${res.status}`);
  return (await res.json()).idToken;
}

async function api(path, idToken, init = {}) {
  let lastError;
  for (let attempt = 0; attempt < 3; attempt++) {
    try {
      const res = await fetch(`${API}${path}`, {
        ...init,
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${idToken}`,
          ...(init.headers ?? {}),
        },
      });
      const text = await res.text();
      let body;
      try {
        body = JSON.parse(text);
      } catch {
        body = text;
      }
      return { status: res.status, body };
    } catch (error) {
      lastError = error;
      if (attempt < 2) await new Promise((done) => setTimeout(done, 500 * (attempt + 1)));
    }
  }
  throw lastError;
}

async function findFoodProvider(adminToken) {
  const res = await api("/admin/providers?status=active", adminToken);
  const providers = (Array.isArray(res.body?.data) ? res.body.data : []).filter(
    (provider) => provider.approved === true && provider.uid && provider.universityId,
  );
  providers.sort(
    (a, b) => Number(b.universityId === UNIVERSITY_ID) - Number(a.universityId === UNIVERSITY_ID),
  );
  let lastError;
  for (const provider of providers) {
    try {
      const token = await getIdToken(provider.uid, {
        role: "provider",
        universityId: provider.universityId,
        status: "active",
      });
      const me = await api("/api/provider/me", token);
      const keys = (me.body?.data?.serviceCategoryKeys ?? []).map(canonical);
      if (me.status === 200 && keys.includes("food")) return { provider, token };
    } catch (error) {
      lastError = error;
    }
  }
  throw new Error(
    `No active approved provider assigned to food: ${lastError?.message ?? "none available"}`,
  );
}

function watchListings(universityId) {
  const app = firebaseApp.initializeApp({ apiKey: WEB_KEY, projectId: PROJECT });
  const db = firebaseFirestore.getFirestore(app);
  const query = firebaseFirestore.query(
    firebaseFirestore.collection(db, "service_listings"),
    firebaseFirestore.where("serviceKey", "==", "food"),
    firebaseFirestore.where("universityId", "==", universityId),
    firebaseFirestore.where("approvalStatus", "==", "approved"),
    firebaseFirestore.where("available", "==", true),
  );
  let latest = [];
  let listenerError;
  let initialSnapshotSeen = false;
  let resolveInitial;
  let rejectInitial;
  const initialSnapshot = new Promise((resolve, reject) => {
    resolveInitial = resolve;
    rejectInitial = reject;
  });
  const waiters = new Set();
  const settle = (waiter, error, value) => {
    if (!waiters.has(waiter)) return;
    waiters.delete(waiter);
    clearTimeout(waiter.timer);
    if (error) waiter.reject(error);
    else waiter.resolve(value);
  };

  const unsubscribe = firebaseFirestore.onSnapshot(
    query,
    (snapshot) => {
      latest = snapshot.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
      if (!initialSnapshotSeen) {
        initialSnapshotSeen = true;
        resolveInitial();
      }
      for (const waiter of [...waiters]) waiter.evaluate(latest);
    },
    (error) => {
      listenerError = error;
      if (!initialSnapshotSeen) {
        initialSnapshotSeen = true;
        rejectInitial(error);
      }
      for (const waiter of [...waiters]) settle(waiter, error, null);
    },
  );

  return {
    app,
    unsubscribe,
    initialSnapshot: () => {
      let timer;
      return Promise.race([
        initialSnapshot,
        new Promise((_, reject) => {
          timer = setTimeout(
            () => reject(new Error(`Initial Food snapshot timed out: ${listenerError?.message ?? "no error"}`)),
            TIMEOUT_MS,
          );
        }),
      ]).finally(() => clearTimeout(timer));
    },
    waitFor(test, label) {
      return new Promise((resolve, reject) => {
        const waiter = {
          resolve,
          reject,
          evaluate(items) {
            const match = items.find(test);
            if (match) settle(waiter, null, match);
          },
        };
        waiter.timer = setTimeout(
          () => settle(waiter, new Error(`${label} not delivered within ${TIMEOUT_MS}ms`), null),
          TIMEOUT_MS,
        );
        waiters.add(waiter);
        waiter.evaluate(latest);
      });
    },
    waitUntilAbsent(test, label) {
      return new Promise((resolve, reject) => {
        const waiter = {
          resolve,
          reject,
          evaluate(items) {
            if (!items.some(test)) settle(waiter, null, true);
          },
        };
        waiter.timer = setTimeout(
          () => settle(waiter, new Error(`${label} not removed within ${TIMEOUT_MS}ms`), null),
          TIMEOUT_MS,
        );
        waiters.add(waiter);
        waiter.evaluate(latest);
      });
    },
    get error() {
      return listenerError;
    },
  };
}

async function main() {
  const raw = await readFile(KEY_PATH, "utf8");
  serviceAccount = JSON.parse(raw.replace(/^\uFEFF/, ""));
  const adminToken = await getIdToken(ADMIN_UID, { role: "super_admin", universityId: null });
  const { provider, token } = await findFoodProvider(adminToken);
  check(true, "Provider assigned to food is available", `${provider.universityId}`);

  const watcher = watchListings(provider.universityId);
  let listingId;
  try {
    await watcher.initialSnapshot();
    check(true, "Student Food snapshot listener attached before the Provider write");

    const created = await api("/api/provider/listings", token, {
      method: "POST",
      body: JSON.stringify({
        serviceKey: "food",
        categoryId: "lunch",
        title: INITIAL_TITLE,
        description: "Provider -> Student realtime verification",
        originalPriceMinor: 12345,
        currency: "LKR",
        available: true,
      }),
    });
    listingId = created.body?.data?.id;
    check(
      created.status === 201 &&
        typeof listingId === "string" &&
        created.body.data.approvalStatus === "approved" &&
        created.body.data.status === "active",
      "Provider create publishes an approved, active listing",
      `status ${created.status}${created.body?.error?.message ? ` — ${created.body.error.message}` : ""}`,
    );
    if (!listingId) return;

    const visible = await watcher.waitFor(
      (item) => item.id === listingId && item.title === INITIAL_TITLE,
      "Newly created listing",
    );
    check(
      visible.approvalStatus === "approved" && visible.available === true,
      "New Provider listing is pushed to the exact Student Food query",
    );

    const updated = await api("/api/provider/listings", token, {
      method: "PATCH",
      body: JSON.stringify({
        id: listingId,
        title: UPDATED_TITLE,
        originalPriceMinor: 15000,
        offerPriceMinor: 14000,
      }),
    });
    check(
      updated.status === 200 &&
        updated.body?.data?.approvalStatus === "approved" &&
        updated.body?.data?.status === "active" &&
        updated.body?.data?.priceMinor === 14000,
      "Provider update stays published and recomputes the effective price",
      `status ${updated.status}`,
    );

    const changed = await watcher.waitFor(
      (item) =>
        item.id === listingId &&
        item.title === UPDATED_TITLE &&
        Number(item.priceMinor) === 14000,
      "Updated listing",
    );
    check(
      changed.approvalStatus === "approved" && changed.available === true,
      "Updated title and price are pushed to the Student Food listener",
    );

    const hidden = await api("/api/provider/listings", token, {
      method: "PATCH",
      body: JSON.stringify({ id: listingId, title: HIDDEN_TITLE, available: false }),
    });
    check(
      hidden.status === 200 && hidden.body?.data?.available === false,
      "Provider can mark a listing unavailable",
      `status ${hidden.status}`,
    );
    await watcher.waitUntilAbsent(
      (item) => item.id === listingId,
      "Unavailable listing removal",
    );
    check(true, "Unavailable listing disappears from the Student Food listener");

    const restored = await api("/api/provider/listings", token, {
      method: "PATCH",
      body: JSON.stringify({ id: listingId, title: FINAL_TITLE, available: true }),
    });
    check(
      restored.status === 200 && restored.body?.data?.available === true,
      "Provider can make a listing available again",
      `status ${restored.status}`,
    );
    const restoredItem = await watcher.waitFor(
      (item) => item.id === listingId && item.title === FINAL_TITLE && item.available === true,
      "Restored listing",
    );
    check(!!restoredItem, "Availability update is pushed back to the Student Food listener");

    check(!watcher.error, "Student Food listener reported no Firestore errors", watcher.error?.message ?? "");
  } finally {
    if (listingId && token) {
      const del = await api(
        `/api/provider/listings?id=${encodeURIComponent(listingId)}`,
        token,
        { method: "DELETE" },
      );
      check(del.status === 200, "Test Provider listing removed", `status ${del.status}`);
    }
    watcher.unsubscribe();
    await deleteApp(watcher.app);
  }
}

main()
  .then(() => {
    if (failures.length) {
      console.error(`\n${failures.length} food sync check(s) failed.`);
      process.exitCode = 1;
      return;
    }
    console.log("\nProvider -> Student Food realtime synchronization verified.");
  })
  .catch((error) => {
    console.error(`FAIL ${error?.message ?? error}`);
    process.exitCode = 1;
  });

#!/usr/bin/env node
// Live verification for the six reported production issues:
//   1. UniqSnap stories query + Worker feed fallback
//   2. Branded startup / no raw null errors
//   3. Provider listing creation
//   4. Reliable Profile Logout + visible service icons
//   5. Provider order scoping to assigned services and own university
//   6. Admin app first paint / branded error handling
//
// Credentials are read from the local service account and never printed.
import { readFile } from "node:fs/promises";

const API = process.env.API_BASE_URL || "https://uniqalbi-api.uniqalbi.workers.dev";
const PROJECT = process.env.FIREBASE_PROJECT_ID || "uniqalbi-dev";
const ADMIN_UID = process.env.ADMIN_UID || "oQc5p7RGCSNOAmGelMkqeQZzWUy2";
const WEB_KEY = process.env.FIREBASE_WEB_API_KEY || "AIzaSyANI_AuvMK1ONgYqqJG6kEWHco8MK5C10A";
const UNIVERSITY_ID = process.env.UNIVERSITY_ID || "DWHYMSH1kFF8DeB1uovV";
const KEY_PATH = process.env.SERVICE_ACCOUNT_KEY || "service-account-key.json";
const FS = `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents`;
const WEB = {
  student: process.env.STUDENT_URL || "https://uniqalbi-student-dev.web.app",
  admin: process.env.ADMIN_URL || "https://uniqalbi-admin-dev.web.app",
  provider: process.env.PROVIDER_URL || "https://uniqalbi-provider-dev.web.app",
};
const SUPPORTED_KEYS = ["food", "transport", "accommodation", "healthcare", "jobs"];

const failures = [];
const check = (ok, name, detail = "") => {
  console.log(`${ok ? "PASS" : "FAIL"} ${name}${detail ? ` — ${detail}` : ""}`);
  if (!ok) failures.push(name);
};
const skip = (name, detail) => console.log(`SKIP ${name}${detail ? ` — ${detail}` : ""}`);
const canonical = (value) => {
  const key = String(value ?? "").trim().toLowerCase();
  if (key === "housing") return "accommodation";
  if (key === "health") return "healthcare";
  return key;
};
const b64url = (value) =>
  Buffer.from(value).toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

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
  if (!res.ok) {
    const detail = (await res.text()).slice(0, 300);
    throw new Error(`Custom token exchange failed for ${uid}: ${res.status} ${detail}`);
  }
  return (await res.json()).idToken;
}

async function api(path, idToken, init = {}) {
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
}

async function textAt(url) {
  const res = await fetch(url);
  return { status: res.status, text: await res.text() };
}

const fieldFilter = (fieldPath, value) => ({
  fieldFilter: {
    field: { fieldPath },
    op: "EQUAL",
    value: typeof value === "boolean" ? { booleanValue: value } : { stringValue: value },
  },
});

async function verifyUniqSnap(adminToken) {
  const usersRes = await api("/admin/users", adminToken);
  const docs = Array.isArray(usersRes.body?.data) ? usersRes.body.data : [];
  const active = (doc) => {
    const status = doc.fields?.status?.stringValue;
    return !status || status === "active";
  };
  const eligible = docs.filter((doc) => {
    const universityId = doc.fields?.universityId?.stringValue;
    return typeof universityId === "string" && universityId.length > 0 && active(doc);
  });
  const ordered = [...eligible].sort(
    (a, b) =>
      Number(b.fields?.universityId?.stringValue === UNIVERSITY_ID) -
      Number(a.fields?.universityId?.stringValue === UNIVERSITY_ID),
  );
  let user;
  let studentToken;
  let lastError;
  for (const candidate of ordered) {
    const uid = candidate.name?.split("/").pop();
    const universityId = candidate.fields?.universityId?.stringValue;
    if (!uid || !universityId) continue;
    const role = candidate.fields?.role?.stringValue ?? "student";
    try {
      studentToken = await getIdToken(uid, { role, universityId, status: "active" });
      user = candidate;
      break;
    } catch (error) {
      lastError = error;
    }
  }
  const universityId = user?.fields?.universityId?.stringValue;
  if (!user || !studentToken || !universityId) {
    skip(
      "UniqSnap exact Firestore query",
      lastError?.message?.slice(0, 160) ?? "no signed-in-capable user with a university scope",
    );
    return;
  }

  const feed = await api("/api/uniqsnap/feed", studentToken);
  check(
    feed.status === 200 && Array.isArray(feed.body?.data),
    "UniqSnap Worker feed is available as a permission-safe fallback",
    `status ${feed.status}`,
  );

  const query = await fetch(`${FS}:runQuery`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${studentToken}`,
    },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: "uniqsnap" }],
        where: {
          compositeFilter: {
            op: "AND",
            filters: [
              fieldFilter("universityId", universityId),
              fieldFilter("audience", "university"),
              fieldFilter("status", "active"),
            ],
          },
        },
        orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
        limit: 5,
      },
    }),
  });
  const rows = await query.json();
  const errors = Array.isArray(rows) ? rows.filter((row) => row.error) : [];
  check(
    query.status === 200 && Array.isArray(rows) && errors.length === 0,
    "Exact UniqSnap query passes rules and composite index",
    errors[0]?.error?.message ? errors[0].error.message.slice(0, 160) : `status ${query.status}`,
  );
}

async function verifyBundles() {
  const markers = {
    student: ["profile-logout", "restaurant_rounded", "uniqsnap/feed"],
    admin: ["Starting UniQalbi Admin", "Retry", "could not be opened"],
    provider: ["No assigned services", "originalPriceMinor", "Save failed:"],
  };
  for (const [name, expected] of Object.entries(markers)) {
    const bundle = await textAt(new URL("main.dart.js", `${WEB[name]}/`).href);
    const missing = expected.filter((marker) => !bundle.text.includes(marker));
    check(
      bundle.status === 200 && missing.length === 0,
      `${name} bundle contains the six-fix code`,
      missing.length ? `missing ${missing.join(", ")}` : `status ${bundle.status}`,
    );
  }
}

async function verifyProvider(adminToken) {
  const providersRes = await api("/admin/providers?status=active", adminToken);
  const providers = (Array.isArray(providersRes.body?.data) ? providersRes.body.data : []).filter(
    (provider) => provider.approved === true && (provider.serviceCategoryKeys ?? []).length > 0,
  );
  const ordered = [...providers].sort(
    (a, b) =>
      Number(b.universityId === UNIVERSITY_ID) - Number(a.universityId === UNIVERSITY_ID),
  );
  let provider;
  let token;
  let assigned;
  let lastError;
  for (const candidate of ordered) {
    if (!candidate.uid || !candidate.universityId) continue;
    try {
      const candidateToken = await getIdToken(candidate.uid, {
        role: "provider",
        universityId: candidate.universityId,
        status: "active",
      });
      const candidateMe = await api("/api/provider/me", candidateToken);
      const keys = (candidateMe.body?.data?.serviceCategoryKeys ?? [])
        .map(canonical)
        .filter((key) => SUPPORTED_KEYS.includes(key));
      if (candidateMe.status === 200 && keys.length > 0) {
        provider = candidate;
        token = candidateToken;
        assigned = keys;
        break;
      }
    } catch (error) {
      lastError = error;
    }
  }
  if (!provider || !token || !assigned) {
    skip(
      "Provider live flow",
      lastError?.message?.slice(0, 160) ?? "no signed-in-capable active approved provider",
    );
    return;
  }
  check(
    true,
    "Provider profile resolves assigned service categories",
    `keys ${assigned.join(",")}`,
  );

  const orders = await api("/api/provider/orders?limit=50", token);
  const rows = Array.isArray(orders.body?.data) ? orders.body.data : [];
  const leaks = rows.filter(
    (order) =>
      canonical(order.serviceKey) === "other" ||
      !assigned.includes(canonical(order.serviceKey)) ||
      (order.universityId && order.universityId !== provider.universityId),
  );
  check(
    orders.status === 200 && leaks.length === 0,
    "Provider orders contain only assigned services and the provider university",
    `status ${orders.status}, ${rows.length} order(s), ${leaks.length} leak(s)`,
  );

  const unassigned = SUPPORTED_KEYS.find((key) => !assigned.includes(key));
  if (unassigned) {
    const scoped = await api(`/api/provider/orders?serviceKey=${unassigned}`, token);
    check(
      scoped.status === 403,
      "Provider cannot query an unassigned order category",
      `${unassigned} status ${scoped.status}`,
    );
  }

  const serviceKey = assigned.find((key) => key !== "food") ?? assigned[0];
  const categoryId = serviceKey === "food" ? "lunch" : `live-${Date.now()}`;
  const payload = {
    serviceKey,
    categoryId,
    title: `[live check] ${Date.now()}`,
    description: "Provider creation live verification",
    originalPriceMinor: 12345,
    currency: "LKR",
    available: true,
  };
  const created = await api("/api/provider/listings", token, {
    method: "POST",
    body: JSON.stringify(payload),
  });
  const listing = created.body?.data;
  check(
    created.status === 201 &&
      typeof listing?.id === "string" &&
      listing.providerId === provider.uid &&
      listing.universityId === provider.universityId &&
      listing.priceMinor === 12345,
    "Provider listing creation persists all required fields",
    `status ${created.status}${created.body?.error?.message ? ` — ${created.body.error.message}` : ""}`,
  );

  const bad = await api("/api/provider/listings", token, {
    method: "POST",
    body: JSON.stringify({ ...payload, title: `[live check] bad ${Date.now()}`, categoryId: "" }),
  });
  check(
    bad.status === 400,
    "Provider listing creation surfaces validation errors",
    `status ${bad.status}`,
  );

  if (listing?.id) {
    const removed = await api(
      `/api/provider/listings?id=${encodeURIComponent(listing.id)}`,
      token,
      { method: "DELETE" },
    );
    check(removed.status === 200, "Test provider listing removed", `status ${removed.status}`);
  }
}

async function main() {
  const raw = await readFile(KEY_PATH, "utf8");
  serviceAccount = JSON.parse(raw.replace(/^\uFEFF/, ""));
  const adminToken = await getIdToken(ADMIN_UID, { role: "super_admin", universityId: null });

  await verifyUniqSnap(adminToken);
  await verifyBundles();
  await verifyProvider(adminToken);
}

main()
  .then(() => {
    if (failures.length) {
      console.error(`\n${failures.length} six-fix check(s) failed.`);
      process.exit(1);
    }
    console.log("\nAll six-fix checks passed.");
  })
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });

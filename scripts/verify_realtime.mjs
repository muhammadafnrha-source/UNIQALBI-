#!/usr/bin/env node
// End-to-end proof of the Admin -> Firestore -> Student snapshot path.
// Creates content through the audited Worker endpoints, immediately reads it
// back with the exact unauthenticated Firestore queries the Student App uses,
// then removes the test documents. No refresh, polling or restart is involved.
import { readFile } from "node:fs/promises";

const API = process.env.API_BASE_URL || "https://uniqalbi-api.uniqalbi.workers.dev";
const PROJECT = process.env.FIREBASE_PROJECT_ID || "uniqalbi-dev";
const UID = process.env.ADMIN_UID || "oQc5p7RGCSNOAmGelMkqeQZzWUy2";
const WEB_KEY = process.env.FIREBASE_WEB_API_KEY || "AIzaSyANI_AuvMK1ONgYqqJG6kEWHco8MK5C10A";
const KEY_PATH = process.env.SERVICE_ACCOUNT_KEY || "service-account-key.json";
const FS = `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents`;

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
  const payload = b64url(
    JSON.stringify({
      iss: sa.client_email,
      sub: sa.client_email,
      aud: "https://identitytoolkit.googleapis.com/google.identity.identitytoolkit.v1.IdentityToolkit",
      iat: now,
      exp: now + 3600,
      uid: UID,
      claims: { role: "super_admin", universityId: null },
    }),
  );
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
  const res = await fetch(`${API}${path}`, {
    ...init,
    headers: { "Content-Type": "application/json", Authorization: `Bearer ${idToken}`, ...(init.headers ?? {}) },
  });
  const text = await res.text();
  let body;
  try { body = JSON.parse(text); } catch { body = text; }
  return { status: res.status, body };
}

const fieldFilter = (fieldPath, value) => ({
  fieldFilter: {
    field: { fieldPath },
    op: "EQUAL",
    value: typeof value === "boolean" ? { booleanValue: value } : { stringValue: value },
  },
});

async function publicQuery(collection, filters) {
  const res = await fetch(`${FS}:runQuery`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: collection }],
        where: { compositeFilter: { op: "AND", filters } },
      },
    }),
  });
  const text = await res.text();
  let body;
  try { body = JSON.parse(text); } catch { body = null; }
  return { status: res.status, body };
}

async function main() {
  const idToken = await idTokenForAdmin();
  const uniRes = await fetch(`${API}/universities`);
  const uniBody = await uniRes.json();
  const universities = Array.isArray(uniBody?.data) ? uniBody.data : [];
  const first = universities[0] ?? {};
  const universityId = first.id ?? first.fields?.id?.stringValue ?? "uni-live-check";
  console.log(`Using university: ${universityId}`);

  // --- Banner: Admin create -> public Firestore read (student banners stream) ---
  const bannerRes = await api(
    "/admin/banners",
    idToken,
    {
      method: "POST",
      body: JSON.stringify({
        title: "[live check] Realtime banner",
        subtitle: "Admin -> Student verification",
        imageUrl: "https://uniqalbi.example.invalid/live-check.png",
        actionRoute: "/services",
        universityIds: [universityId],
        status: "active",
        order: 999,
      }),
    },
  );
  const bannerId = bannerRes.body?.data?.id;
  check(bannerRes.status === 201 && typeof bannerId === "string", "Admin creates banner", `status ${bannerRes.status}`);

  if (bannerId) {
    const read = await fetch(`${FS}/banners/${encodeURIComponent(bannerId)}`);
    const doc = await read.json();
    check(
      read.status === 200 && doc.fields?.title?.stringValue === "[live check] Realtime banner",
      "New banner immediately visible to unauthenticated Student snapshot",
      `status ${read.status}`,
    );
    const del = await api(`/admin/banners/${encodeURIComponent(bannerId)}`, idToken, { method: "DELETE" });
    check(del.status === 200, "Test banner removed", `status ${del.status}`);
  }

  // --- Announcement: Admin publish -> exact Student announcements snapshot ---
  const announcementRes = await api(
    "/admin/announcements",
    idToken,
    {
      method: "POST",
      body: JSON.stringify({
        title: "[live check] Realtime announcement",
        body: "Admin -> Student verification",
        universityIds: [universityId],
        status: "published",
      }),
    },
  );
  const announcementId = announcementRes.body?.data?.id;
  check(announcementRes.status === 201 && typeof announcementId === "string", "Admin publishes announcement", `status ${announcementRes.status}`);
  if (announcementId) {
    const query = await publicQuery("announcements", [fieldFilter("status", "published")]);
    const found = Array.isArray(query.body)
      ? query.body.some((row) => row.document?.name?.endsWith(`/${announcementId}`))
      : false;
    check(
      query.status === 200 && found,
      "Published announcement immediately matches Student snapshot query",
      `status ${query.status}`,
    );
    const del = await api(`/admin/announcements/${encodeURIComponent(announcementId)}`, idToken, { method: "DELETE" });
    check(del.status === 200, "Test announcement removed", `status ${del.status}`);
  }

  // --- Listing: Admin create + approve -> exact Student listings query ---
  const createRes = await api(
    "/admin/listings",
    idToken,
    {
      method: "POST",
      body: JSON.stringify({
        universityId,
        serviceKey: "food",
        categoryId: "lunch",
        title: "[live check] Realtime meal",
        description: "Admin -> Student verification",
        priceMinor: 100,
        currency: "LKR",
        available: true,
      }),
    },
  );
  const listingId = createRes.body?.data?.id;
  check(createRes.status === 201 && typeof listingId === "string", "Admin creates listing", `status ${createRes.status}`);

  if (listingId) {
    const approve = await api("/admin/listings", idToken, {
      method: "PATCH",
      body: JSON.stringify({ id: listingId, approvalStatus: "approved" }),
    });
    check(approve.status === 200, "Admin approves listing", `status ${approve.status}`);

    const query = await publicQuery("service_listings", [
      fieldFilter("serviceKey", "food"),
      fieldFilter("universityId", universityId),
      fieldFilter("approvalStatus", "approved"),
      fieldFilter("available", true),
    ]);
    const found = Array.isArray(query.body)
      ? query.body.some((row) => row.document?.name?.endsWith(`/${listingId}`))
      : false;
    check(
      query.status === 200 && found,
      "Approved listing immediately matches Student snapshot query (index + rules)",
      `status ${query.status}`,
    );
    const del = await api(`/admin/listings/${encodeURIComponent(listingId)}`, idToken, { method: "DELETE" });
    check(del.status === 200, "Test listing removed", `status ${del.status}`);
  }
}

main()
  .then(() => {
    if (failures.length) {
      console.error(`\n${failures.length} realtime check(s) failed.`);
      process.exit(1);
    }
    console.log("\nAdmin -> Student realtime path verified.");
  })
  .catch((error) => {
    console.error(error.message);
    process.exit(1);
  });

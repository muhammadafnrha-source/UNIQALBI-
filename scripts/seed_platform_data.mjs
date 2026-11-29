#!/usr/bin/env node
// Idempotent dev seeding for admin-managed catalogs. Uses the local service
// account only; never prints credentials.
import { readFile } from "node:fs/promises";

const PROJECT = process.env.FIREBASE_PROJECT_ID || "uniqalbi-dev";
const KEY_PATH = process.env.SERVICE_ACCOUNT_KEY || "service-account-key.json";
const API_BASE = process.env.API_BASE_URL || "https://uniqalbi-api.uniqalbi.workers.dev";

const serviceCategories = [
  ["food", "Food", "restaurant", 1],
  ["transport", "Transport", "directions_bus", 2],
  ["accommodation", "Housing", "home", 3],
  ["healthcare", "Health", "local_hospital", 4],
  ["jobs", "Jobs", "work", 5],
  ["community", "Community", "forum", 6],
  ["uniqsnap", "UniqSnap", "camera_alt", 7],
  ["kalbi_ai", "Kalbi AI", "auto_awesome", 8],
  ["drone_delivery", "Drone Delivery", "flight", 9],
];

const foodCategories = [
  ["breakfast", "Breakfast", 1],
  ["lunch", "Lunch", 2],
  ["evening_snacks", "Evening Snacks", 3],
  ["dinner", "Dinner", 4],
  ["others", "Others", 5],
];

function b64url(input) {
  return Buffer.from(input)
    .toString("base64")
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
}

async function accessToken(serviceAccount) {
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = b64url(JSON.stringify({
    iss: serviceAccount.client_email,
    scope: "https://www.googleapis.com/auth/datastore",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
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
    new TextEncoder().encode(`${header}.${claims}`),
  );
  const jwt = `${header}.${claims}.${Buffer.from(sig).toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")}`;
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: `grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer&assertion=${jwt}`,
  });
  if (!res.ok) throw new Error(`Token exchange failed: ${res.status}`);
  return (await res.json()).access_token;
}

const str = (value) => ({ stringValue: value });
const int = (value) => ({ integerValue: String(value) });
const bool = (value) => ({ booleanValue: value });
const ts = () => ({ timestampValue: new Date().toISOString() });

async function writeDoc(token, collection, id, fields) {
  const res = await fetch(
    `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents/${collection}?documentId=${encodeURIComponent(id)}`,
    {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
      body: JSON.stringify({ fields: { ...fields, updatedAt: ts() } }),
    },
  );
  if (!res.ok) {
    const text = await res.text();
    throw new Error(`${collection}/${id}: ${res.status} ${text}`);
  }
  console.log(`seeded ${collection}/${id}`);
}

async function main() {
  const raw = await readFile(KEY_PATH, "utf8");
  const serviceAccount = JSON.parse(raw.replace(/^\uFEFF/, ""));
  const token = await accessToken(serviceAccount);
  const now = ts();

  for (const [key, name, icon, order] of serviceCategories) {
    await writeDoc(token, "service_categories", key, {
      id: str(key), key: str(key), name: str(name), icon: str(icon),
      description: str(`${name} services`), order: int(order), status: str("active"),
      createdAt: now,
    });
  }

  for (const [key, name, order] of foodCategories) {
    await writeDoc(token, "food_categories", key, {
      id: str(key), key: str(key), name: str(name), order: int(order), status: str("active"),
      createdAt: now,
    });
  }

  await writeDoc(token, "announcements", "welcome", {
    id: str("welcome"), title: str("Welcome to UniQalbi"),
    body: str("Explore food, transport, accommodation and more from your university."),
    universityIds: { arrayValue: { values: [] } }, status: str("published"),
    publishedAt: now, priority: int(0), createdAt: now,
  });

  const res = await fetch(`${API_BASE}/health`).catch(() => null);
  console.log(res?.ok ? "Live Worker reachable." : "Live Worker not reachable; seeding did not depend on it.");
}

main().catch((error) => {
  console.error(error.message);
  process.exit(1);
});

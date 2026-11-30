#!/usr/bin/env node
// Live checks for the new UniqSnap, orders, RBAC, branding and startup paths.
import { readFile } from "node:fs/promises";

const API = process.env.API_BASE_URL || "https://uniqalbi-api.uniqalbi.workers.dev";
const UID = process.env.ADMIN_UID || "oQc5p7RGCSNOAmGelMkqeQZzWUy2";
const WEB_KEY = process.env.FIREBASE_WEB_API_KEY || "AIzaSyANI_AuvMK1ONgYqqJG6kEWHco8MK5C10A";
const KEY_PATH = process.env.SERVICE_ACCOUNT_KEY || "service-account-key.json";
const UNIVERSITY_ID = process.env.UNIVERSITY_ID || "DWHYMSH1kFF8DeB1uovV";
const WEB = {
  student: process.env.STUDENT_URL || "https://uniqalbi-student-dev.web.app",
  admin: process.env.ADMIN_URL || "https://uniqalbi-admin-dev.web.app",
  provider: process.env.PROVIDER_URL || "https://uniqalbi-provider-dev.web.app",
};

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

async function textAt(url) {
  const res = await fetch(url);
  return { status: res.status, text: await res.text() };
}

async function main() {
  const token = await idTokenForAdmin();

  const windowStatus = await api("/api/uniqsnap/window-status", token);
  const ws = windowStatus.body?.data ?? {};
  check(
    windowStatus.status === 200 && ws.limit === 3 && typeof ws.key === "string" &&
      typeof ws.windowDate === "string" && ws.remaining >= 0 && ws.remaining <= 3,
    "UniqSnap window-status returns canonical quota data",
    `status ${windowStatus.status}, key ${ws.key ?? "none"}`,
  );

  const orders = await api("/admin/orders?limit=5", token);
  check(
    orders.status === 200 && Array.isArray(orders.body?.data) && orders.body?.meta,
    "Unified admin orders endpoint",
    `status ${orders.status}`,
  );

  const scoped = await api(
    `/admin/orders?universityId=${encodeURIComponent(UNIVERSITY_ID)}&serviceKey=food&limit=5`,
    token,
  );
  check(
    scoped.status === 200 && scoped.body?.meta?.universityId === UNIVERSITY_ID,
    "Admin orders university scope is reported",
    `status ${scoped.status}`,
  );

  const ordersAdmins = await api("/admin/orders-admins", token);
  check(
    ordersAdmins.status === 200 && Array.isArray(ordersAdmins.body?.data),
    "Orders-admin lifecycle endpoint",
    `status ${ordersAdmins.status}`,
  );

  const providerOrders = await api("/api/provider/orders?limit=1", token);
  check(
    providerOrders.status === 403,
    "Provider orders route rejects a non-provider admin",
    `status ${providerOrders.status}`,
  );

  const markers = {
    student: ["uniqsnap/window-status", "uniqsnap_views"],
    admin: ["orders_admin", "orders-admins"],
    provider: ["provider/orders", "originalPriceMinor"],
  };
  for (const [name, base] of Object.entries(WEB)) {
    const origin = new URL(base).origin;
    const html = await textAt(base);
    check(
      html.status === 200 && html.text.includes("boot-splash") &&
        html.text.includes("flutter_bootstrap.js") && html.text.includes("theme-color"),
      `${name} web shell paints a branded boot splash`,
      `status ${html.status}`,
    );
    check(
      !html.text.includes("www.gstatic.com/firebasejs"),
      `${name} web shell has no blocking Firebase compat scripts`,
    );

    const bootstrap = await textAt(new URL("flutter_bootstrap.js", `${base}/`).href);
    check(
      bootstrap.status === 200 && bootstrap.text.includes("onEntrypointLoaded") &&
        bootstrap.text.includes("initializeEngine") && bootstrap.text.includes("runApp"),
      `${name} bootstrap hands off from the HTML splash`,
      `status ${bootstrap.status}`,
    );

    const manifest = await textAt(new URL("manifest.json", `${base}/`).href);
    let manifestBody = null;
    try { manifestBody = JSON.parse(manifest.text); } catch { /* checked below */ }
    check(
      manifest.status === 200 && manifestBody?.background_color === "#FFF6EF" &&
        Array.isArray(manifestBody?.icons) && manifestBody.icons.length >= 2,
      `${name} manifest has branded background and icons`,
      `status ${manifest.status}`,
    );

    const iconPaths = (manifestBody?.icons ?? []).map((icon) => icon.src).filter(Boolean);
    for (const iconPath of iconPaths.slice(0, 2)) {
      const icon = await fetch(new URL(iconPath, `${base}/`).href);
      check(icon.status === 200, `${name} manifest icon ${iconPath}`, `status ${icon.status}`);
    }

    const bundle = await textAt(new URL("main.dart.js", `${base}/`).href);
    const missing = markers[name].filter((marker) => !bundle.text.includes(marker));
    check(
      bundle.status === 200 && missing.length === 0,
      `${name} bundle contains the new feature code`,
      missing.length ? `missing ${missing.join(", ")}` : `status ${bundle.status}`,
    );
    check(
      bundle.text.includes(`"${API.replace(/\/$/, "")}"`),
      `${name} bundle embeds the exact Worker URL`,
    );
    check(
      !bundle.text.includes(`${API.replace(/\/$/, "")} --dart-define`),
      `${name} bundle has no injected define text`,
    );
    void origin;
  }
}

main()
  .then(() => {
    if (failures.length) {
      console.error(`\n${failures.length} new-feature check(s) failed.`);
      process.exit(1);
    }
    console.log("\nAll new-feature checks passed.");
  })
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });

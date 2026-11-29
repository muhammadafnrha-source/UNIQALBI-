#!/usr/bin/env node
const API = process.env.API_BASE_URL || "https://uniqalbi-api.uniqalbi.workers.dev";
const WEB = {
  student: process.env.STUDENT_URL || "https://uniqalbi-student-dev.web.app",
  admin: process.env.ADMIN_URL || "https://uniqalbi-admin-dev.web.app",
  provider: process.env.PROVIDER_URL || "https://uniqalbi-provider-dev.web.app",
};

const fail = [];
const check = (ok, name, detail = "") => {
  console.log(`${ok ? "PASS" : "FAIL"} ${name}${detail ? ` — ${detail}` : ""}`);
  if (!ok) fail.push(name);
};

async function getJson(path) {
  const res = await fetch(`${API}${path}`);
  const text = await res.text();
  let body;
  try { body = JSON.parse(text); } catch { body = text; }
  return { status: res.status, body };
}

async function main() {
  const health = await getJson("/health");
  check(health.status === 200, "Worker /health", `status ${health.status}`);

  const universities = await getJson("/universities");
  check(universities.status === 200 && Array.isArray(universities.body?.data ?? universities.body), "Public universities", `status ${universities.status}`);

  const services = await getJson("/services");
  check(services.status === 200, "Public services", `status ${services.status}`);

  for (const [name, url] of Object.entries(WEB)) {
    const res = await fetch(url);
    const html = await res.text();
    // Flutter 3.24+ emits flutter_bootstrap.js; older builds used main.dart.js
    // directly. Accept either so this checks the deployment, not the toolchain.
    check(
      res.status === 200 &&
        (html.includes("flutter_bootstrap.js") || html.includes("main.dart.js")),
      `${name} web app`,
      `status ${res.status}`,
    );
    const jsRes = await fetch(new URL("main.dart.js", `${url}/`));
    const js = await jsRes.text();
    const expected = name === "student" ? "food_categories" : name === "admin" ? "banners" : "serviceCategoryKeys";
    check(jsRes.status === 200 && js.includes(expected), `${name} bundle contains latest code`, `expected "${expected}"`);
  }
}

main()
  .then(() => {
    if (fail.length) {
      console.error(`\n${fail.length} live check(s) failed.`);
      process.exit(1);
    }
    console.log("\nAll live checks passed.");
  })
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });

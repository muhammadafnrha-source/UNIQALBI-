// Explicit origin allowlist. Never reflect arbitrary Origin headers when
// credentials are enabled: that would let any site read authenticated responses.
import type { Env } from "../types";

const LOCAL_HOSTS = new Set(["localhost", "127.0.0.1", "::1", "[::1]"]);

function normalise(value: string): string {
  return value.trim().replace(/\/+$/, "");
}

function splitList(value: string | undefined): string[] {
  return (value ?? "")
    .split(",")
    .map(normalise)
    .filter(Boolean);
}

export function isAllowedOrigin(origin: string | undefined | null, env: Env): boolean {
  if (!origin) return false;
  let url: URL;
  try {
    url = new URL(origin);
  } catch {
    return false;
  }
  if (url.protocol !== "https:" && url.protocol !== "http:") return false;

  const host = url.hostname.replace(/^\[|\]$/g, "").toLowerCase();
  if (LOCAL_HOSTS.has(host)) return true;

  const project = (env.FIREBASE_PROJECT_ID ?? "").toLowerCase();
  const projectHosts = project
    ? [`${project}.web.app`, `${project}.firebaseapp.com`]
    : [];
  // Firebase Hosting sites are named per app (e.g. uniqalbi-student-dev), not
  // after the project id. They must be configured explicitly or every browser
  // request with an Authorization header fails CORS preflight.
  const siteHosts = splitList(env.FIREBASE_HOSTING_SITES).flatMap((site) => [
    `${site.toLowerCase()}.web.app`,
    `${site.toLowerCase()}.firebaseapp.com`,
  ]);

  if ([...projectHosts, ...siteHosts].includes(host)) return true;
  return splitList(env.ALLOWED_ORIGINS).includes(normalise(origin));
}

/** Hono CORS callback: allowed origins are echoed, everything else gets no header. */
export function resolveCorsOrigin(origin: string | undefined, env: Env): string | null {
  if (!isAllowedOrigin(origin, env)) return null;
  return origin ?? null;
}

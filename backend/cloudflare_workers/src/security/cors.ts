// Explicit origin allowlist. Never reflect arbitrary Origin headers when
// credentials are enabled.
import type { Env } from "../types";

const LOCAL_HOSTS = new Set(["localhost", "127.0.0.1", "::1", "[::1]"]);

function normalise(value: string): string {
  return value.trim().replace(/\/+$/, "");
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
  if (project) {
    if (host === `${project}.web.app` || host === `${project}.firebaseapp.com`) return true;
  }

  const extra = (env.ALLOWED_ORIGINS ?? "")
    .split(",")
    .map(normalise)
    .filter(Boolean);
  return extra.includes(normalise(origin));
}

/** Hono CORS callback: allowed origins are echoed, everything else gets no header. */
export function resolveCorsOrigin(origin: string | undefined, env: Env): string | null {
  if (!isAllowedOrigin(origin, env)) return null;
  return origin ?? null;
}

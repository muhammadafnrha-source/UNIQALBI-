// src/services/googleAuth.ts
// Service-account OAuth2 token minting for Google APIs (FCM, Firestore REST).
import type { Env } from "../types";

export const SCOPES = {
  fcm: "https://www.googleapis.com/auth/firebase.messaging",
  datastore: "https://www.googleapis.com/auth/datastore",
  cloudPlatform: "https://www.googleapis.com/auth/cloud-platform",
} as const;

const cache = new Map<string, { token: string; expires: number }>();

function base64Url(input: string | Uint8Array): string {
  const bytes = typeof input === "string" ? new TextEncoder().encode(input) : input;
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

/** Mint (and cache) a Google OAuth2 access token using the Worker's service account. */
export async function getGoogleAccessToken(env: Env, scope: string = SCOPES.fcm): Promise<string> {
  const now = Date.now();
  const cached = cache.get(scope);
  if (cached && cached.expires > now + 60_000) return cached.token;

  const sa = env.FIREBASE_SERVICE_ACCOUNT ? JSON.parse(env.FIREBASE_SERVICE_ACCOUNT) : null;
  if (!sa?.client_email || !sa?.private_key) throw new Error("FIREBASE_SERVICE_ACCOUNT not configured");

  const iat = Math.floor(now / 1000);
  const header = { alg: "RS256", typ: "JWT" };
  const claims = {
    iss: sa.client_email as string,
    scope,
    aud: "https://oauth2.googleapis.com/token",
    iat,
    exp: iat + 3600,
  };
  const unsigned = `${base64Url(JSON.stringify(header))}.${base64Url(JSON.stringify(claims))}`;

  const pem = (sa.private_key as string).replace(/-----BEGIN PRIVATE KEY-----/, "").replace(/-----END PRIVATE KEY-----/, "").replace(/\s/g, "");
  const binary = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", binary.buffer, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(unsigned));
  const jwt = `${unsigned}.${base64Url(new Uint8Array(sig))}`;

  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: `grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer&assertion=${jwt}`,
  });
  if (!res.ok) throw new Error(`Token exchange failed: ${res.status} ${await res.text()}`);
  const data = (await res.json()) as { access_token: string; expires_in: number };
  cache.set(scope, { token: data.access_token, expires: now + data.expires_in * 1000 });
  return data.access_token;
}

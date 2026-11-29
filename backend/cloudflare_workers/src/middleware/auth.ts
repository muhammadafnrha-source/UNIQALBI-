// src/middleware/auth.ts
import type { Context, Next } from "hono";
import type { Env, Variables, AuthedUser } from "../types";
import { Errors } from "../types";
import { verifyFirebaseIdToken } from "../security/firebaseAuth";

// Loads user profile + role from Firestore via REST? We'll use a minimal Firestore
// REST client helper. For simplicity, store role/university on a Firestore doc
// `users/{uid}` and read via fetch with service account? Workers can't easily
// use firebase-admin without node compat. We'll use Firestore REST API with
// an ID token? Actually server-side needs service account. Alternative: store
// role claims in Firebase custom claims (set via admin SDK elsewhere) and read
// from the decoded token. For MVP, read role/university from token custom claims
// (set by an admin function). Fall back to Firestore REST using an API key for
// public reads? Firestore rules allow authenticated user to read own doc, but
// Workers has no user session beyond token. 

// Pragmatic approach: decode token, then fetch user doc via Firestore REST using
// the user's own ID token (Firestore rules allow owner read). This works because
// the token belongs to the user.
async function fetchUserDoc(projectId: string, uid: string, idToken: string) {
  const url = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents/users/${uid}`;
  const res = await fetch(url, { headers: { Authorization: `Bearer ${idToken}` } });
  if (!res.ok) return null;
  const data = (await res.json()) as { fields?: Record<string, { stringValue?: string; arrayValue?: { values?: { stringValue?: string }[] } }> };
  const f = data.fields ?? {};
  return {
    role: f.role?.stringValue ?? "student",
    universityId: f.universityId?.stringValue ?? null,
    permissions: (f.permissions?.arrayValue?.values ?? []).map((v) => v.stringValue ?? "").filter(Boolean),
  };
}

export async function authMiddleware(c: Context<{ Bindings: Env; Variables: Variables }>, next: Next) {
  const header = c.req.header("Authorization");
  if (!header?.startsWith("Bearer ")) throw Errors.unauthorized();
  const token = header.slice(7).trim();
  let decoded;
  try {
    decoded = await verifyFirebaseIdToken(token, c.env.FIREBASE_PROJECT_ID);
  } catch {
    throw Errors.unauthorized("Invalid or expired token");
  }

  let profile = { role: "student", universityId: null as string | null, permissions: [] as string[] };
  try {
    const fetched = await fetchUserDoc(c.env.FIREBASE_PROJECT_ID, decoded.uid, token);
    if (fetched) profile = fetched;
  } catch {
    // fall back to token claims
    const claims = decoded as Record<string, unknown>;
    profile = {
      role: (claims.role as string) ?? "student",
      universityId: (claims.universityId as string) ?? null,
      permissions: (claims.permissions as string[]) ?? [],
    };
  }

  const user: AuthedUser = {
    uid: decoded.uid,
    email: decoded.email,
    role: profile.role,
    universityId: profile.universityId,
    permissions: profile.permissions,
    rawToken: token,
  };
  c.set("user", user);
  await next();
}

export function requireRole(...roles: string[]) {
  return async (c: Context<{ Bindings: Env; Variables: Variables }>, next: Next) => {
    const user = c.get("user");
    if (!user || !roles.includes(user.role)) throw Errors.forbidden();
    await next();
  };
}

export function requirePermission(...perms: string[]) {
  return async (c: Context<{ Bindings: Env; Variables: Variables }>, next: Next) => {
    const user = c.get("user");
    if (!user) throw Errors.unauthorized();
    if (user.role === "super_admin") { await next(); return; }
    const has = perms.every((p) => user.permissions.includes(p));
    if (!has) throw Errors.forbidden();
    await next();
  };
}

export function requireUniversityScope() {
  return async (c: Context<{ Bindings: Env; Variables: Variables }>, next: Next) => {
    const user = c.get("user");
    if (user.role === "super_admin" || user.role === "platform_admin") { await next(); return; }
    if (!user.universityId) throw Errors.forbidden("No university scope");
    await next();
  };
}

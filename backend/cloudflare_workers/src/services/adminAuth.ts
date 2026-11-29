// Firebase Auth administration from the Worker.
//
// Workers with nodejs_compat can use firebase-admin, but its availability is
// deployment-dependent. The default (and fallback) path uses the service-account
// authorized Identity Toolkit admin REST API, which works on Workers without
// Node built-ins. Set USE_FIREBASE_ADMIN_AUTH=true to prefer firebase-admin/auth.
import type { Env } from "../types";
import { getGoogleAccessToken, SCOPES } from "./googleAuth";

export interface AuthUserInput {
  email: string;
  password?: string;
  displayName?: string;
  emailVerified?: boolean;
}

interface AuthAdmin {
  createUser(input: AuthUserInput): Promise<{ uid: string }>;
  setClaims(uid: string, claims: Record<string, unknown>): Promise<void>;
  resetPassword(uid: string, password: string): Promise<void>;
  disable(uid: string): Promise<void>;
}

function serviceAccount(env: Env): { projectId: string; clientEmail: string; privateKey: string } | null {
  if (!env.FIREBASE_SERVICE_ACCOUNT) return null;
  try {
    const sa = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT) as {
      project_id?: string;
      client_email?: string;
      private_key?: string;
    };
    if (!sa.project_id || !sa.client_email || !sa.private_key) return null;
    return {
      projectId: sa.project_id,
      clientEmail: sa.client_email,
      privateKey: sa.private_key.replace(/\\n/g, "\n"),
    };
  } catch {
    return null;
  }
}

async function adminSdk(env: Env): Promise<AuthAdmin | null> {
  if (env.USE_FIREBASE_ADMIN_AUTH !== "true") return null;
  const sa = serviceAccount(env);
  if (!sa) return null;
  try {
    const appMod = await import("firebase-admin/app");
    const authMod = await import("firebase-admin/auth");
    const existing = appMod.getApps();
    const app = existing[0] ?? appMod.initializeApp({
      credential: appMod.cert({
        projectId: sa.projectId,
        clientEmail: sa.clientEmail,
        privateKey: sa.privateKey,
      }),
    });
    const auth = authMod.getAuth(app);
    return {
      async createUser(input) {
        const user = await auth.createUser({
          ...(input.email ? { email: input.email } : {}),
          ...(input.password ? { password: input.password } : {}),
          ...(input.displayName ? { displayName: input.displayName } : {}),
          ...(input.emailVerified !== undefined ? { emailVerified: input.emailVerified } : {}),
        });
        return { uid: user.uid };
      },
      async setClaims(uid, claims) {
        await auth.setCustomUserClaims(uid, claims);
      },
      async resetPassword(uid, password) {
        await auth.updateUser(uid, { password });
      },
      async disable(uid) {
        await auth.updateUser(uid, { disabled: true });
      },
    };
  } catch (error) {
    console.warn("firebase-admin/auth unavailable; using Identity Toolkit", error);
    return null;
  }
}

async function identityToolkit(env: Env, path: string, payload: Record<string, unknown>): Promise<any> {
  const token = await getGoogleAccessToken(env, SCOPES.cloudPlatform);
  const projectId = env.FIREBASE_PROJECT_ID || serviceAccount(env)?.projectId;
  if (!projectId) throw new Error("FIREBASE_PROJECT_ID not configured");
  const res = await fetch(
    `https://identitytoolkit.googleapis.com/v1/projects/${encodeURIComponent(projectId)}/${path}`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(payload),
    },
  );
  if (!res.ok) {
    throw new Error(`Identity Toolkit ${path} failed: ${res.status} ${await res.text()}`);
  }
  return res.json();
}

export async function createAuthUser(env: Env, input: AuthUserInput): Promise<{ uid: string }> {
  const sdk = await adminSdk(env);
  if (sdk) return sdk.createUser(input);
  const data = await identityToolkit(env, "accounts", {
    ...(input.email ? { email: input.email } : {}),
    ...(input.password ? { password: input.password } : {}),
    ...(input.displayName ? { displayName: input.displayName } : {}),
    ...(input.emailVerified !== undefined ? { emailVerified: input.emailVerified } : {}),
  });
  if (typeof data.localId !== "string" || !data.localId) {
    throw new Error("Identity Toolkit did not return a localId");
  }
  return { uid: data.localId };
}

/** Set verified custom claims via either Firebase Admin or Identity Toolkit. */
export async function setCustomClaims(
  env: Env,
  uid: string,
  claims: Record<string, unknown>,
): Promise<void> {
  const sdk = await adminSdk(env);
  if (sdk) {
    await sdk.setClaims(uid, claims);
    return;
  }
  await identityToolkit(env, "accounts:update", {
    localId: uid,
    customAttributes: JSON.stringify(claims),
  });
}

export async function resetAuthPassword(env: Env, uid: string, password: string): Promise<void> {
  const sdk = await adminSdk(env);
  if (sdk) {
    await sdk.resetPassword(uid, password);
    return;
  }
  await identityToolkit(env, "accounts:update", { localId: uid, password });
}

export async function disableAuthUser(env: Env, uid: string): Promise<void> {
  const sdk = await adminSdk(env);
  if (sdk) {
    await sdk.disable(uid);
    return;
  }
  await identityToolkit(env, "accounts:update", { localId: uid, disableUser: true });
}

export async function lookupAuthUser(env: Env, uid: string): Promise<Record<string, any> | null> {
  const data = await identityToolkit(env, "accounts:lookup", { localId: [uid] });
  const users = Array.isArray(data.users) ? data.users : [];
  return (users[0] as Record<string, any>) ?? null;
}

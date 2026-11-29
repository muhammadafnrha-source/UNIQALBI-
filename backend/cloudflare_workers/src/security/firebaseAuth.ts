// src/security/firebaseAuth.ts
import { createRemoteJWKSet, jwtVerify } from "jose";
import type { Env, DecodedToken } from "../types";

const JWKS = createRemoteJWKSet(
  new URL("https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com"),
);

export async function verifyFirebaseIdToken(
  token: string,
  projectId: string,
): Promise<DecodedToken> {
  const { payload } = await jwtVerify(token, JWKS, {
    issuer: `https://securetoken.google.com/${projectId}`,
    audience: projectId,
  });

  if (!payload.sub || typeof payload.sub !== "string") {
    throw new Error("Missing subject");
  }
  if (payload.sub.length > 128) throw new Error("Invalid subject");

  return {
    uid: payload.sub,
    email: (payload.email as string) ?? null,
    iat: payload.iat as number,
    exp: payload.exp as number,
    ...payload,
  };
}

// src/types.ts
export interface Env {
  ENVIRONMENT: string;
  FIREBASE_PROJECT_ID: string;
  PUBLIC_ASSETS: R2Bucket;
  PRIVATE_ASSETS: R2Bucket;
  COMMUNITY_MEDIA: R2Bucket;
  EPHEMERAL_MEDIA: R2Bucket;
  RATE_LIMIT: KVNamespace;
  FIREBASE_SERVICE_ACCOUNT?: string;
  R2_ACCESS_KEY_ID?: string;
  R2_SECRET_ACCESS_KEY?: string;
  R2_ACCOUNT_ID?: string;
  PAYMENT_GATEWAY_SECRET?: string;
  APP_CHECK_KEY?: string;
  /** Comma-separated additional CORS origins (exact origin, no wildcards). */
  ALLOWED_ORIGINS?: string;
  /** Firebase Hosting site IDs; each is allowed on *.web.app / *.firebaseapp.com. */
  FIREBASE_HOSTING_SITES?: string;
  /** Set to "true" to prefer firebase-admin/auth instead of Identity Toolkit REST. */
  USE_FIREBASE_ADMIN_AUTH?: string;
  /** Optional CDN/custom-domain bases; when absent, /media/<bucket>/<key> serves the object. */
  PUBLIC_ASSETS_BASE_URL?: string;
  COMMUNITY_MEDIA_BASE_URL?: string;
  /** S3 API bucket names. Defaults are dev-only; each environment sets its own. */
  R2_PUBLIC_BUCKET?: string;
  R2_PRIVATE_BUCKET?: string;
  R2_COMMUNITY_BUCKET?: string;
  R2_EPHEMERAL_BUCKET?: string;
}

export interface DecodedToken {
  uid: string;
  email: string | null;
  iat: number;
  exp: number;
  [key: string]: unknown;
}

export interface AuthedUser {
  uid: string;
  email: string | null;
  role: string;
  universityId: string | null;
  permissions: string[];
  rawToken: string;
}

export interface ProviderProfile {
  uid: string;
  email: string | null;
  displayName: string;
  universityId: string | null;
  serviceCategoryKeys: string[];
  serviceCategoryIds: string[];
  status: string;
  approved: boolean;
}

export type Variables = {
  user: AuthedUser;
  requestId: string;
  providerProfile?: ProviderProfile;
};

export class AppError extends Error {
  constructor(
    public code: string,
    public status: number,
    message: string,
    public details?: unknown,
  ) {
    super(message);
    this.name = "AppError";
  }
}

export const Errors = {
  unauthorized: (m = "Unauthorized") => new AppError("UNAUTHORIZED", 401, m),
  forbidden: (m = "Forbidden") => new AppError("FORBIDDEN", 403, m),
  notFound: (m = "Not found") => new AppError("NOT_FOUND", 404, m),
  validation: (m: string, d?: unknown) => new AppError("VALIDATION_ERROR", 400, m, d),
  conflict: (m: string) => new AppError("CONFLICT", 409, m),
  rateLimited: (m = "Rate limited") => new AppError("RATE_LIMITED", 429, m),
  internal: (m = "Internal error") => new AppError("INTERNAL_ERROR", 500, m),
};

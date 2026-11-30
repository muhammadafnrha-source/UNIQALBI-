// Shared Firestore REST document helpers used by Worker-only routes.
// All writes here are authenticated with the Worker service account so client
// security rules cannot be used to mutate privileged collections.
import type { Env, AuthedUser } from "../types";
import { Errors } from "../types";
import { privilegedFetch, writeAudit } from "./firestore";

export type Fields = Record<string, any>;

export function toValue(value: unknown): any {
  if (value === null || value === undefined) return { nullValue: null };
  if (typeof value === "string") return { stringValue: value };
  if (typeof value === "boolean") return { booleanValue: value };
  if (typeof value === "number") return Number.isInteger(value)
    ? { integerValue: String(value) }
    : { doubleValue: value };
  if (value instanceof Date) return { timestampValue: value.toISOString() };
  if (Array.isArray(value)) return { arrayValue: { values: value.map(toValue) } };
  if (typeof value === "object") {
    return {
      mapValue: {
        fields: Object.fromEntries(
          Object.entries(value as Record<string, unknown>).map(([k, v]) => [k, toValue(v)]),
        ),
      },
    };
  }
  return { stringValue: String(value) };
}

export function fromValue(value: any): any {
  if (!value || typeof value !== "object") return null;
  if ("stringValue" in value) return value.stringValue;
  if ("integerValue" in value) return Number(value.integerValue);
  if ("doubleValue" in value) return Number(value.doubleValue);
  if ("booleanValue" in value) return value.booleanValue;
  if ("timestampValue" in value) return value.timestampValue;
  if ("nullValue" in value) return null;
  if ("geoPointValue" in value) return value.geoPointValue;
  if ("arrayValue" in value) {
    return ((value.arrayValue?.values ?? []) as any[]).map(fromValue);
  }
  if ("mapValue" in value) {
    return Object.fromEntries(
      Object.entries(value.mapValue?.fields ?? {}).map(([k, v]) => [k, fromValue(v)]),
    );
  }
  return null;
}

/** Convert a Firestore REST document into a plain object that includes its id. */
export function parseDoc(doc: any): Record<string, any> {
  const out: Record<string, any> = { id: doc?.name?.split("/").pop() ?? "" };
  for (const [key, value] of Object.entries(doc?.fields ?? {})) {
    out[key] = fromValue(value);
  }
  return out;
}

export function makeFields(values: Record<string, unknown>): Fields {
  return Object.fromEntries(
    Object.entries(values)
      .filter(([, v]) => v !== undefined)
      .map(([k, v]) => [k, toValue(v)]),
  );
}

export function updateMask(fields: Fields): string {
  return Object.keys(fields)
    .map((field) => `updateMask.fieldPaths=${encodeURIComponent(field)}`)
    .join("&");
}

export function timestamps(now = new Date().toISOString()): Fields {
  return { createdAt: { timestampValue: now }, updatedAt: { timestampValue: now } };
}

export async function getDocument(env: Env, path: string): Promise<Record<string, any> | null> {
  const res = await privilegedFetch(env, path.replace(/^\//, ""));
  if (!res.ok) return null;
  return parseDoc(await res.json());
}

export async function listDocuments(env: Env, path: string): Promise<Record<string, any>[]> {
  const res = await privilegedFetch(env, path.replace(/^\//, ""));
  if (!res.ok) return [];
  const data = (await res.json()) as { documents?: any[] };
  return (data.documents ?? []).map(parseDoc);
}

export interface DocFilter {
  field: string;
  op?: "EQUAL" | "IN" | "NOT_EQUAL" | "GREATER_THAN_OR_EQUAL" | "LESS_THAN_OR_EQUAL" | "ARRAY_CONTAINS";
  value: unknown;
}

export function buildWhere(filters: DocFilter[]): any | undefined {
  if (filters.length === 0) return undefined;
  const parts = filters.map(({ field, op = "EQUAL", value }) => ({
    fieldFilter: { field: { fieldPath: field }, op, value: toValue(value) },
  }));
  return parts.length === 1 ? parts[0] : { compositeFilter: { op: "AND", filters: parts } };
}

/** Run a Firestore structured query with the service account. */
export async function queryDocuments(
  env: Env,
  collection: string,
  filters: DocFilter[] = [],
  options: { limit?: number; orderBy?: { field: string; direction?: "ASCENDING" | "DESCENDING" }[] } = {},
): Promise<Record<string, any>[]> {
  const structuredQuery: Record<string, unknown> = {
    from: [{ collectionId: collection }],
    limit: options.limit ?? 500,
  };
  const where = buildWhere(filters);
  if (where) structuredQuery.where = where;
  if (options.orderBy?.length) {
    structuredQuery.orderBy = options.orderBy.map((o) => ({
      field: { fieldPath: o.field },
      direction: o.direction ?? "ASCENDING",
    }));
  }
  const res = await privilegedFetch(env, ":runQuery", {
    method: "POST",
    body: JSON.stringify({ structuredQuery }),
  });
  if (!res.ok) throw Errors.internal("Firestore query failed");
  const rows = (await res.json()) as { document?: any }[];
  return rows.map((r) => r.document).filter(Boolean).map(parseDoc);
}

export async function createDocument(
  env: Env,
  collection: string,
  id: string,
  values: Record<string, unknown>,
): Promise<void> {
  const res = await privilegedFetch(
    env,
    `${encodeURIComponent(collection)}?documentId=${encodeURIComponent(id)}`,
    { method: "POST", body: JSON.stringify({ fields: makeFields(values) }) },
  );
  if (!res.ok) throw Errors.internal(`Failed to create ${collection} document`);
}

/**
 * Create a document only when its id is still free. Returns false when another
 * writer created the same id (Firestore reports ALREADY_EXISTS as HTTP 409).
 * Existing createDocument behaviour is intentionally unchanged.
 */
export async function createDocumentIfAbsent(
  env: Env,
  collection: string,
  id: string,
  values: Record<string, unknown>,
): Promise<boolean> {
  const res = await privilegedFetch(
    env,
    `${encodeURIComponent(collection)}?documentId=${encodeURIComponent(id)}`,
    { method: "POST", body: JSON.stringify({ fields: makeFields(values) }) },
  );
  if (res.status === 409) return false;
  if (!res.ok) throw Errors.internal(`Failed to create ${collection} document`);
  return true;
}

export async function patchDocument(
  env: Env,
  path: string,
  values: Record<string, unknown>,
): Promise<void> {
  const fields = makeFields(values);
  const res = await privilegedFetch(
    env,
    `${path.replace(/^\//, "")}?${updateMask(fields)}`,
    { method: "PATCH", body: JSON.stringify({ fields }) },
  );
  if (!res.ok) throw Errors.internal(`Failed to update ${path} document`);
}

export async function deleteDocument(env: Env, path: string): Promise<void> {
  const res = await privilegedFetch(env, path.replace(/^\//, ""), { method: "DELETE" });
  if (!res.ok) throw Errors.internal(`Failed to delete ${path} document`);
}

/** Record an audited mutation. Audit writes never fail the originating request. */
export function auditMutation(
  env: Env,
  user: AuthedUser,
  action: string,
  targetType: string,
  targetId: string,
  details?: Record<string, string>,
): Promise<void> {
  return writeAudit(env, {
    actorId: user.uid,
    action,
    targetType,
    targetId,
    ...(user.universityId ? { universityId: user.universityId } : {}),
    ...(details ? { details } : {}),
  });
}

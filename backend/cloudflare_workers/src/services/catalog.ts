// Canonical catalogue definitions shared by seed endpoints and server-side
// validation. Keys and student destinations come from docs/platform_contracts_v2.md.
import type { Env } from "../types";
import { Errors } from "../types";
import { listDocuments } from "./firestoreDocs";

export const FOOD_CATEGORY_KEYS = [
  "breakfast",
  "lunch",
  "evening_snacks",
  "dinner",
  "others",
] as const;

export const FOOD_CATEGORIES = [
  { id: "breakfast", key: "breakfast", name: "Breakfast", order: 1, status: "active" },
  { id: "lunch", key: "lunch", name: "Lunch", order: 2, status: "active" },
  { id: "evening_snacks", key: "evening_snacks", name: "Evening Snacks", order: 3, status: "active" },
  { id: "dinner", key: "dinner", name: "Dinner", order: 4, status: "active" },
  { id: "others", key: "others", name: "Others", order: 5, status: "active" },
] as const;

export const SERVICE_CATEGORIES = [
  { key: "food", name: "Food", description: "Campus food and meal vendors", icon: "restaurant", order: 1, status: "active", route: "/food" },
  { key: "transport", name: "Transport", description: "Campus transport and rides", icon: "directions_bus", order: 2, status: "active", route: "/transport" },
  { key: "accommodation", name: "Accommodation", description: "Halls, hostels and housing", icon: "apartment", order: 3, status: "active", route: "/accommodation" },
  { key: "housing", name: "Housing", description: "Housing listings", icon: "home", order: 4, status: "active", route: "/accommodation" },
  { key: "healthcare", name: "Healthcare", description: "Clinics, doctors and appointments", icon: "medical_services", order: 5, status: "active", route: "/healthcare" },
  { key: "health", name: "Health", description: "Health services", icon: "health_and_safety", order: 6, status: "active", route: "/healthcare" },
  { key: "jobs", name: "Jobs", description: "Student jobs and internships", icon: "work", order: 7, status: "active", route: "/jobs" },
  { key: "community", name: "Community", description: "Campus community feed", icon: "forum", order: 8, status: "active", route: "/community" },
  { key: "uniqsnap", name: "UniqSnap", description: "Ephemeral campus snaps", icon: "photo_camera", order: 9, status: "active", route: "/uniqsnap/camera" },
  { key: "kalbi_ai", name: "Kalbi AI", description: "AI assistant (coming soon)", icon: "smart_toy", order: 10, status: "active", route: "/coming-soon/kalbi_ai" },
  { key: "drone_delivery", name: "Drone Delivery", description: "Drone delivery (coming soon)", icon: "flight", order: 11, status: "active", route: "/coming-soon/drone_delivery" },
] as const;

export const SUPPORTED_SERVICE_KEYS: ReadonlySet<string> = new Set(
  SERVICE_CATEGORIES.map((c) => c.key),
);

export function isSupportedServiceKey(key: unknown): key is string {
  return typeof key === "string" && SUPPORTED_SERVICE_KEYS.has(key);
}

/** Validate and normalise service category keys assigned to a provider. */
export function parseServiceCategoryKeys(value: unknown): string[] {
  if (!Array.isArray(value) || value.length === 0 || value.length > SERVICE_CATEGORIES.length) {
    throw Errors.validation("serviceCategoryKeys must be a non-empty array");
  }
  const keys = value.map((key) => {
    if (!isSupportedServiceKey(key)) throw Errors.validation(`Unsupported service category: ${String(key)}`);
    return key;
  });
  return [...new Set(keys)];
}

/**
 * Re-check categories against active Firestore category documents. On a fresh
 * project (no seeded categories yet) the canonical list is authoritative.
 */
export async function validateServiceCategoryKeys(
  env: Env,
  value: unknown,
): Promise<{ keys: string[]; ids: string[] }> {
  const keys = parseServiceCategoryKeys(value);
  const docs = await listDocuments(env, "service_categories?pageSize=200");
  const active = new Map<string, string>();
  for (const doc of docs) {
    if (doc.key && doc.status !== "inactive") active.set(String(doc.key), String(doc.id));
  }
  if (active.size > 0) {
    for (const key of keys) {
      if (!active.has(key)) throw Errors.validation(`Service category is not available: ${key}`);
    }
  }
  const ids = keys.map((key) => active.get(key)).filter((id): id is string => Boolean(id));
  return { keys, ids };
}

/** Validate that a university exists and is active before assigning it. */
export async function validateUniversity(env: Env, universityId: string): Promise<string> {
  const res = await listDocuments(env, `universities?pageSize=500`);
  const university = res.find((doc) => String(doc.id) === universityId);
  if (!university) throw Errors.validation("University not found");
  if (university.status === "inactive") throw Errors.validation("University is inactive");
  return universityId;
}

export function isFoodCategoryKey(key: unknown): key is string {
  return typeof key === "string" && (FOOD_CATEGORY_KEYS as readonly string[]).includes(key);
}

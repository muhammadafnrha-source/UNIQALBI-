// Idempotent catalogue seed endpoints for a fresh Firebase project.
import { Hono } from "hono";
import type { Env, Variables } from "../types";
import { requireAdminRoles } from "../middleware/auth";
import { FOOD_CATEGORIES, SERVICE_CATEGORIES } from "../services/catalog";
import {
  auditMutation,
  createDocument,
  getDocument,
  patchDocument,
} from "../services/firestoreDocs";

export const adminSeedRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
adminSeedRoutes.use("*", requireAdminRoles("super_admin", "platform_admin"));

async function seedCollection(
  env: Env,
  collection: string,
  entries: readonly Record<string, unknown>[],
): Promise<{ created: number; updated: number; total: number }> {
  let created = 0;
  let updated = 0;
  for (const entry of entries) {
    const id = String(entry.id ?? entry.key);
    const current = await getDocument(env, `${collection}/${encodeURIComponent(id)}`);
    const values: Record<string, unknown> = { ...entry, id };
    if (current) {
      // Restore an inactive seeded category but never overwrite custom edits.
      if (current.status === "inactive") {
        await patchDocument(env, `${collection}/${encodeURIComponent(id)}`, {
          status: "active",
          updatedBy: "seed",
          updatedAt: new Date().toISOString(),
        });
        updated += 1;
      }
      continue;
    }
    await createDocument(env, collection, id, {
      ...values,
      createdBy: "seed",
      createdAt: new Date().toISOString(),
      updatedAt: new Date().toISOString(),
    });
    created += 1;
  }
  return { created, updated, total: entries.length };
}

adminSeedRoutes.post("/food-categories", async (c) => {
  const result = await seedCollection(c.env, "food_categories", FOOD_CATEGORIES as any);
  await auditMutation(c.env, c.get("user"), "seed.food_categories", "food_categories", "all", {
    created: String(result.created),
    updated: String(result.updated),
  });
  return c.json({ data: result });
});

adminSeedRoutes.post("/service-categories", async (c) => {
  const entries = SERVICE_CATEGORIES.map(({ route: _route, ...category }) => category);
  const result = await seedCollection(c.env, "service_categories", entries as any);
  await auditMutation(c.env, c.get("user"), "seed.service_categories", "service_categories", "all", {
    created: String(result.created),
    updated: String(result.updated),
  });
  return c.json({ data: result });
});

adminSeedRoutes.post("/all", async (c) => {
  const food = await seedCollection(c.env, "food_categories", FOOD_CATEGORIES as any);
  const services = await seedCollection(
    c.env,
    "service_categories",
    SERVICE_CATEGORIES.map(({ route: _route, ...category }) => category) as any,
  );
  await auditMutation(c.env, c.get("user"), "seed.all", "catalogue", "all", {
    created: String(food.created + services.created),
    updated: String(food.updated + services.updated),
  });
  return c.json({ data: { foodCategories: food, serviceCategories: services } });
});

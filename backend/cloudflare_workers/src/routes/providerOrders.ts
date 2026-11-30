// Provider-facing order queue. Every request is scoped to the authenticated
// provider profile uid and university; archived/hidden orders are excluded.
import { Hono } from "hono";
import { z } from "zod";
import type { Env, ProviderProfile, Variables } from "../types";
import { Errors } from "../types";
import {
  assertProviderCategoryAssignment,
  canonicalServiceKey,
  requireActiveProvider,
  resolveProviderServiceKeys,
} from "../middleware/auth";

import { isSupportedServiceKey } from "../services/catalog";
import {
  auditMutation,
  getDocument,
  patchDocument,
  queryDocuments,
  type DocFilter,
} from "../services/firestoreDocs";
import { isVendorOwner } from "./food";
import { ORDER_COLLECTIONS, orderItemView, orderServiceKey } from "./adminOrders";

export const providerOrderRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
providerOrderRoutes.use("*", requireActiveProvider);

function profile(c: any): ProviderProfile {
  const value = c.get("providerProfile") as ProviderProfile | undefined;
  if (!value) throw Errors.forbidden("Provider profile unavailable");
  return value;
}

function providerUniversity(c: any): string {
  const p = profile(c);
  const universityId = p.universityId ?? c.get("user")?.universityId;
  if (!universityId) throw Errors.forbidden("No university scope");
  return universityId;
}

/** Only provider-owned identifiers count; an employer/student id does not. */
async function isProviderOrder(c: any, doc: Record<string, any>): Promise<boolean> {
  const uid = profile(c).uid;
  if (doc.providerId === uid || doc.vendorId === uid || doc.ownerId === uid) {
    return true;
  }
  return isVendorOwner(c.env, uid, doc);
}

function orderServiceKeyFor(collection: string, doc: Record<string, any>): string | null {
  const key = canonicalServiceKey(orderServiceKey(collection, doc));
  return key && isSupportedServiceKey(key) ? key : null;
}

/** A loaded doc must be a same-university, provider-owned, assigned order. */
async function assertProviderOrderScope(
  c: any,
  collection: string,
  doc: Record<string, any>,
): Promise<void> {
  const universityId = providerUniversity(c);
  if (!doc.universityId || doc.universityId !== universityId) {
    throw Errors.forbidden("Cross-university access denied");
  }
  if (!(await isProviderOrder(c, doc))) {
    throw Errors.forbidden("Order does not belong to provider");
  }
  const key = orderServiceKeyFor(collection, doc);
  if (!key) throw Errors.validation("Unsupported order collection");
  await assertProviderCategoryAssignment(c, key, doc.categoryId ? String(doc.categoryId) : null);
}

const statusSchema = z.object({ status: z.string().min(1).max(64) });

providerOrderRoutes.get("/orders", async (c) => {
  const universityId = providerUniversity(c);
  const status = c.req.query("status");
  const requestedKey = c.req.query("serviceKey");
  const requested = requestedKey ? canonicalServiceKey(requestedKey) : null;
  const assigned = await resolveProviderServiceKeys(c);
  // Query input is a filter only. It can never widen the provider's scope.
  if (requested && !assigned.includes(requested)) {
    throw Errors.forbidden(`Provider is not assigned to ${requestedKey}`);
  }
  const limitRaw = parseInt(c.req.query("limit") ?? "100", 10);
  const limit = Math.min(Number.isFinite(limitRaw) && limitRaw > 0 ? limitRaw : 100, 500);

  const lists = await Promise.all(
    Object.keys(ORDER_COLLECTIONS).map(async (collection) => {
      const filters: DocFilter[] = [{ field: "universityId", value: universityId }];
      if (status) filters.push({ field: "status", value: status });
      const docs = await queryDocuments(c.env, collection, filters, { limit });
      const owned: Record<string, any>[] = [];
      for (const doc of docs) {
        if (doc.archivedAt || doc.hiddenForProvider === true || doc.hiddenForAdmin === true) continue;
        if (!doc.universityId || doc.universityId !== universityId) continue;
        const key = orderServiceKeyFor(collection, doc);
        if (!key || !assigned.includes(key)) continue;
        if (requested && requested !== key) continue;
        if (await isProviderOrder(c, doc)) owned.push(doc);
      }
      return owned.map((doc) => orderItemView(String(doc.id ?? ""), collection, doc));
    }),
  );

  const data = lists
    .flat()
    .sort((a, b) => String(b.createdAt ?? "").localeCompare(String(a.createdAt ?? "")))
    .slice(0, limit);
  return c.json({ data, meta: { universityId } });
});

providerOrderRoutes.patch("/orders/:collection/:id/status", async (c) => {
  const user = c.get("user");
  const collection = c.req.param("collection");
  const config = ORDER_COLLECTIONS[collection];
  if (!config) throw Errors.validation("Unsupported order collection");
  const id = c.req.param("id");
  const parsed = statusSchema.safeParse(await c.req.json().catch(() => null));
  if (!parsed.success) throw Errors.validation("status is required", parsed.error.flatten());
  const status = parsed.data.status;

  const doc = await getDocument(c.env, `${collection}/${encodeURIComponent(id)}`);
  if (!doc) throw Errors.notFound("Order not found");
  await assertProviderOrderScope(c, collection, doc);
  if (doc.archivedAt || doc.hiddenForProvider === true) throw Errors.validation("Order is archived");
  const current = String(doc.status ?? "");
  if (!config.transitions[current]?.includes(status)) {
    throw Errors.validation(`Invalid transition ${current} -> ${status}`);
  }

  const now = new Date().toISOString();
  const values = {
    status,
    updatedAt: now,
    updatedBy: user.uid,
    statusChangedAt: now,
    statusChangedBy: user.uid,
  };
  await patchDocument(c.env, `${collection}/${encodeURIComponent(id)}`, values);
  await auditMutation(c.env, user, "provider_order.status.update", collection, id, {
    from: current,
    to: status,
  });
  return c.json({ data: orderItemView(id, collection, { ...doc, ...values }) });
});

providerOrderRoutes.post("/orders/:collection/:id/archive", async (c) => {
  const user = c.get("user");
  const collection = c.req.param("collection");
  if (!ORDER_COLLECTIONS[collection]) throw Errors.validation("Unsupported order collection");
  const id = c.req.param("id");
  const doc = await getDocument(c.env, `${collection}/${encodeURIComponent(id)}`);
  if (!doc) throw Errors.notFound("Order not found");
  await assertProviderOrderScope(c, collection, doc);

  const archivedAt = new Date().toISOString();
  await patchDocument(c.env, `${collection}/${encodeURIComponent(id)}`, {
    archivedAt,
    archivedBy: user.uid,
    hiddenForProvider: true,
    updatedAt: archivedAt,
    updatedBy: user.uid,
  });
  await auditMutation(c.env, user, "provider_order.archive", collection, id);
  return c.json({ data: { id, archivedAt } });
});

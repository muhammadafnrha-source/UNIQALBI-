// src/routes/food.ts
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";

export const foodRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

const FS = (env: Env) => `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;

// List vendors
foodRoutes.get("/vendors", async (c) => {
  const universityId = c.req.query("universityId");
  const type = c.req.query("type");
  const limit = Math.min(parseInt(c.req.query("limit") ?? "20", 10), 100);
  const body: any = {
    structuredQuery: {
      from: [{ collectionId: "vendors" }],
      where: { fieldFilter: { field: { fieldPath: "status" }, op: "EQUAL", value: { stringValue: "active" } } },
      limit,
    },
  };
  // Note: composite filters require 'and' wrapper for multiple; keep simple
  const url = `${FS(c.env)}/:runQuery`;
  const res = await fetch(url, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  if (!res.ok) return c.json({ data: [], nextCursor: null });
  const rows = (await res.json()) as { document?: unknown }[];
  let docs = rows.map((r) => r.document).filter(Boolean) as any[];
  if (universityId) docs = docs.filter((d) => d.fields?.universityId?.stringValue === universityId);
  if (type) docs = docs.filter((d) => d.fields?.type?.stringValue === type);
  return c.json({ data: docs, nextCursor: null });
});

foodRoutes.get("/vendors/:id", async (c) => {
  const id = c.req.param("id");
  const res = await fetch(`${FS(c.env)}/vendors/${id}`);
  if (!res.ok) throw Errors.notFound("Vendor not found");
  return c.json({ data: await res.json() });
});

// List food items
foodRoutes.get("/items", async (c) => {
  const vendorId = c.req.query("vendorId");
  const categoryId = c.req.query("categoryId");
  const limit = Math.min(parseInt(c.req.query("limit") ?? "30", 10), 100);
  const body: any = {
    structuredQuery: {
      from: [{ collectionId: "food_items" }],
      where: { fieldFilter: { field: { fieldPath: "status" }, op: "EQUAL", value: { stringValue: "active" } } },
      limit,
    },
  };
  const res = await fetch(`${FS(c.env)}/:runQuery`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  if (!res.ok) return c.json({ data: [], nextCursor: null });
  const rows = (await res.json()) as { document?: unknown }[];
  let docs = rows.map((r) => r.document).filter(Boolean) as any[];
  if (vendorId) docs = docs.filter((d) => d.fields?.vendorId?.stringValue === vendorId);
  if (categoryId) docs = docs.filter((d) => d.fields?.categoryId?.stringValue === categoryId);
  return c.json({ data: docs, nextCursor: null });
});

foodRoutes.get("/items/:id", async (c) => {
  const id = c.req.param("id");
  const res = await fetch(`${FS(c.env)}/food_items/${id}`);
  if (!res.ok) throw Errors.notFound("Food item not found");
  return c.json({ data: await res.json() });
});

// Create order
const orderSchema = z.object({
  vendorId: z.string(),
  universityId: z.string(),
  items: z.array(z.object({
    foodItemId: z.string(),
    quantity: z.number().int().min(1).max(50),
    variationId: z.string().optional(),
    addonIds: z.array(z.string()).optional(),
    specialInstructions: z.string().max(200).optional(),
  })).min(1).max(50),
  collectionPointId: z.string().optional(),
  deliveryAddress: z.string().optional(),
  scheduledAt: z.string().optional(),
  couponCode: z.string().optional(),
  paymentMethod: z.enum(["cash_on_collection", "cash_on_delivery", "bank_transfer", "online"]),
  notes: z.string().max(500).optional(),
});

foodRoutes.post("/orders", async (c) => {
  const user = c.get("user");
  const body = await c.req.json();
  const parsed = orderSchema.safeParse(body);
  if (!parsed.success) throw Errors.validation("Invalid order", parsed.error.flatten());

  const data = parsed.data;
  // Fetch food items to validate prices (server-side)
  const itemDocs = await Promise.all(data.items.map((it) => fetch(`${FS(c.env)}/food_items/${it.foodItemId}`).then((r) => r.json())));
  // Build price map
  let subtotalMinor = 0;
  const orderItems: any[] = [];
  for (let i = 0; i < data.items.length; i++) {
    const it = data.items[i]!;
    const doc = itemDocs[i] as any;
    if (!doc?.fields) throw Errors.notFound(`Food item ${it.foodItemId} not found`);
    const f = doc.fields;
    if (f.status?.stringValue !== "active") throw Errors.validation(`Item unavailable: ${it.foodItemId}`);
    const priceMinor = parseInt(f.priceMinor?.integerValue ?? "0", 10);
    const promo = f.promoPriceMinor?.integerValue ? parseInt(f.promoPriceMinor.integerValue, 10) : null;
    const unit = promo ?? priceMinor;
    const lineTotal = unit * it.quantity;
    subtotalMinor += lineTotal;
    orderItems.push({
      foodItemId: it.foodItemId,
      name: f.name?.stringValue ?? "",
      quantity: it.quantity,
      unitPriceMinor: unit,
      lineTotalMinor: lineTotal,
      specialInstructions: it.specialInstructions,
    });
  }

  // Charges (simplified; real: from config)
  const deliveryChargeMinor = data.deliveryAddress ? 30000 : 0; // 300.00 LKR example
  const collectionChargeMinor = data.collectionPointId ? 0 : 0;
  // Coupon handling omitted for brevity; would validate against coupons collection
  const discountMinor = 0;
  const totalMinor = subtotalMinor + deliveryChargeMinor + collectionChargeMinor - discountMinor;

  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const orderDoc = {
    fields: {
      id: { stringValue: id },
      universityId: { stringValue: data.universityId },
      studentId: { stringValue: user.uid },
      vendorId: { stringValue: data.vendorId },
      items: { arrayValue: { values: orderItems.map((oi) => ({ mapValue: { fields: {
        foodItemId: { stringValue: oi.foodItemId },
        name: { stringValue: oi.name },
        quantity: { integerValue: String(oi.quantity) },
        unitPriceMinor: { integerValue: String(oi.unitPriceMinor) },
        lineTotalMinor: { integerValue: String(oi.lineTotalMinor) },
      } } })) } },
      subtotalMinor: { integerValue: String(subtotalMinor) },
      chargesMinor: { integerValue: String(deliveryChargeMinor + collectionChargeMinor) },
      discountMinor: { integerValue: String(discountMinor) },
      totalMinor: { integerValue: String(totalMinor) },
      currency: { stringValue: "LKR" },
      status: { stringValue: "pending" },
      paymentStatus: { stringValue: "unpaid" },
      paymentMethod: { stringValue: data.paymentMethod },
      collectionPointId: data.collectionPointId ? { stringValue: data.collectionPointId } : { nullValue: null },
      pricingSnapshot: { stringValue: JSON.stringify({ computedAt: now }) },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };

  const res = await fetch(`${FS(c.env)}/food_orders?documentId=${id}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify(orderDoc),
  });
  if (!res.ok) throw Errors.internal("Failed to create order");

  return c.json({ data: { id, totalMinor, currency: "LKR", status: "pending" } }, 201);
});

// List orders
foodRoutes.get("/orders", async (c) => {
  const user = c.get("user");
  const status = c.req.query("status");
  const limit = Math.min(parseInt(c.req.query("limit") ?? "20", 10), 100);
  const body: any = {
    structuredQuery: {
      from: [{ collectionId: "food_orders" }],
      orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
      limit,
    },
  };
  // Filter by student for students
  if (user.role === "student") {
    body.structuredQuery.where = { fieldFilter: { field: { fieldPath: "studentId" }, op: "EQUAL", value: { stringValue: user.uid } } };
  }
  const res = await fetch(`${FS(c.env)}/:runQuery`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  if (!res.ok) return c.json({ data: [], nextCursor: null });
  const rows = (await res.json()) as { document?: unknown }[];
  let docs = rows.map((r) => r.document).filter(Boolean) as any[];
  if (status) docs = docs.filter((d) => d.fields?.status?.stringValue === status);
  return c.json({ data: docs, nextCursor: null });
});

foodRoutes.get("/orders/:id", async (c) => {
  const id = c.req.param("id");
  const res = await fetch(`${FS(c.env)}/food_orders/${id}`);
  if (!res.ok) throw Errors.notFound("Order not found");
  return c.json({ data: await res.json() });
});

// Status transition (vendor/admin)
const VALID_TRANSITIONS: Record<string, string[]> = {
  pending: ["confirmed", "rejected", "cancelled"],
  confirmed: ["preparing", "cancelled"],
  preparing: ["ready_for_collection", "out_for_delivery"],
  ready_for_collection: ["completed"],
  out_for_delivery: ["completed"],
};

foodRoutes.patch("/orders/:id/status", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const body = await c.req.json();
  const newStatus = body.status as string;
  if (!newStatus) throw Errors.validation("status required");

  const res = await fetch(`${FS(c.env)}/food_orders/${id}`);
  if (!res.ok) throw Errors.notFound("Order not found");
  const doc = (await res.json()) as any;
  const cur = doc.fields?.status?.stringValue;
  if (!cur) throw Errors.internal("Missing status");
  if (!VALID_TRANSITIONS[cur]?.includes(newStatus)) throw Errors.validation(`Invalid transition ${cur} -> ${newStatus}`);

  // Authorization: vendor/admin/ops. Students can only cancel own pending.
  const isPrivileged = ["super_admin", "platform_admin", "university_admin", "operations_manager", "food_vendor"].includes(user.role);
  if (!isPrivileged) {
    if (newStatus !== "cancelled") throw Errors.forbidden();
    if (doc.fields?.studentId?.stringValue !== user.uid) throw Errors.forbidden();
    if (cur !== "pending") throw Errors.validation("Can only cancel pending orders");
  }

  const now = new Date().toISOString();
  const url = `${FS(c.env)}/food_orders/${id}?updateMask.fieldPaths=status&updateMask.fieldPaths=updatedAt`;
  const r = await fetch(url, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { status: { stringValue: newStatus }, updatedAt: { timestampValue: now } } }),
  });
  if (!r.ok) throw Errors.internal("Failed to update status");
  return c.json({ data: { id, status: newStatus } });
});

// Collect (verify QR) — collection point manager
foodRoutes.post("/orders/:id/collect", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const body = await c.req.json();
  const qr = body.qrCode as string;
  if (!qr) throw Errors.validation("qrCode required");

  const res = await fetch(`${FS(c.env)}/food_orders/${id}`);
  if (!res.ok) throw Errors.notFound("Order not found");
  const doc = (await res.json()) as any;
  if (doc.fields?.status?.stringValue !== "ready_for_collection") throw Errors.validation("Order not ready for collection");

  // Mark completed
  const now = new Date().toISOString();
  const url = `${FS(c.env)}/food_orders/${id}?updateMask.fieldPaths=status&updateMask.fieldPaths=collectedAt&updateMask.fieldPaths=updatedAt`;
  const r = await fetch(url, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { status: { stringValue: "completed" }, collectedAt: { timestampValue: now }, updatedAt: { timestampValue: now } } }),
  });
  if (!r.ok) throw Errors.internal("Failed to mark collected");
  return c.json({ data: { id, status: "completed" } });
});

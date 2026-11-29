// src/routes/payments.ts
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";

export const paymentRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
const FS = (env: Env) => `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;

paymentRoutes.post("/intent", async (c) => {
  const user = c.get("user");
  const body = await c.req.json();
  const schema = z.object({
    referenceType: z.string(),
    referenceId: z.string(),
    amountMinor: z.number().int().positive(),
    method: z.string(),
    idempotencyKey: z.string().optional(),
  });
  const parsed = schema.safeParse(body);
  if (!parsed.success) throw Errors.validation("Invalid payment", parsed.error.flatten());

  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const doc = {
    fields: {
      id: { stringValue: id },
      userId: { stringValue: user.uid },
      referenceType: { stringValue: parsed.data.referenceType },
      referenceId: { stringValue: parsed.data.referenceId },
      amountMinor: { integerValue: String(parsed.data.amountMinor) },
      currency: { stringValue: "LKR" },
      method: { stringValue: parsed.data.method },
      status: { stringValue: "pending" },
      webhookVerified: { booleanValue: false },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await fetch(`${FS(c.env)}/payments?documentId=${id}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${user.rawToken}`, "Content-Type": "application/json" },
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to create payment");
  return c.json({ data: { id, status: "pending" } }, 201);
});

paymentRoutes.get("/:id", async (c) => {
  const id = c.req.param("id");
  const res = await fetch(`${FS(c.env)}/payments/${id}`);
  if (!res.ok) throw Errors.notFound("Payment not found");
  return c.json({ data: await res.json() });
});

// Webhook endpoint (no auth; verified by provider signature)
paymentRoutes.post("/webhook/:provider", async (c) => {
  const provider = c.req.param("provider");
  const raw = await c.req.text();
  // Verify signature per provider (omitted; must implement)
  // Idempotent processing: check providerTxnId exists
  console.log("Webhook received", provider, raw.slice(0, 200));
  return c.json({ received: true });
});

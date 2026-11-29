// src/routes/comingSoon.ts
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";

export const comingSoonRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();
const FS = (env: Env) => `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;

comingSoonRoutes.get("/:key", async (c) => {
  const key = c.req.param("key");
  const res = await fetch(`${FS(c.env)}/coming_soon_pages/${key}`);
  if (!res.ok) {
    // Default content
    return c.json({ data: { key, title: key, description: "Coming soon", enabled: true } });
  }
  return c.json({ data: await res.json() });
});

comingSoonRoutes.post("/:key/waitlist", async (c) => {
  const body = await c.req.json();
  const email = body.email as string;
  if (!email) throw Errors.validation("email required");
  const user = (c as any).get?.("user");
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const doc = {
    fields: {
      id: { stringValue: id },
      serviceKey: { stringValue: c.req.param("key") },
      email: { stringValue: email },
      userId: user?.uid ? { stringValue: user.uid } : { nullValue: null },
      createdAt: { timestampValue: now },
    },
  };
  const res = await fetch(`${FS(c.env)}/coming_soon_waitlists?documentId=${id}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(doc),
  });
  if (!res.ok) throw Errors.internal("Failed to register");
  return c.json({ data: { id } }, 201);
});

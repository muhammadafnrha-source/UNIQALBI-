// src/routes/config.ts
import { Hono } from "hono";
import type { Env, Variables } from "../types";
import { Errors } from "../types";

export const configRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

// Public: app config (branding, theme, login layout)
configRoutes.get("/app", async (c) => {
  const url = `https://firestore.googleapis.com/v1/projects/${c.env.FIREBASE_PROJECT_ID}/databases/(default)/documents/app_config/global`;
  const res = await fetch(url);
  if (!res.ok) return c.json({ data: null });
  return c.json({ data: await res.json() });
});

configRoutes.get("/university/:id", async (c) => {
  const id = c.req.param("id");
  const url = `https://firestore.googleapis.com/v1/projects/${c.env.FIREBASE_PROJECT_ID}/databases/(default)/documents/university_config/${id}`;
  const res = await fetch(url);
  if (!res.ok) return c.json({ data: null });
  return c.json({ data: await res.json() });
});

configRoutes.get("/login", async (c) => {
  const url = `https://firestore.googleapis.com/v1/projects/${c.env.FIREBASE_PROJECT_ID}/databases/(default)/documents/login_config/global`;
  const res = await fetch(url);
  if (!res.ok) return c.json({ data: null });
  return c.json({ data: await res.json() });
});

configRoutes.get("/dashboard", async (c) => {
  const url = `https://firestore.googleapis.com/v1/projects/${c.env.FIREBASE_PROJECT_ID}/databases/(default)/documents/dashboard_config/global`;
  const res = await fetch(url);
  if (!res.ok) return c.json({ data: null });
  return c.json({ data: await res.json() });
});

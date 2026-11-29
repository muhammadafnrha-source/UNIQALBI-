// src/routes/health.ts
import { Hono } from "hono";
import type { Env } from "../types";
export const healthRoutes = new Hono<{ Bindings: Env }>();
healthRoutes.get("/", (c) => c.json({ status: "ok", env: c.env.ENVIRONMENT, time: new Date().toISOString() }));

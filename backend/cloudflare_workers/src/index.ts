// src/index.ts
import { Hono } from "hono";
import { cors } from "hono/cors";
import { logger } from "hono/logger";
import { HTTPException } from "hono/http-exception";
import type { Env, Variables } from "./types";
import { Errors } from "./types";
import { authMiddleware } from "./middleware/auth";
import { rateLimit } from "./middleware/rateLimit";

import { healthRoutes } from "./routes/health";
import { userRoutes } from "./routes/users";
import { universityRoutes } from "./routes/universities";
import { configRoutes } from "./routes/config";
import { serviceRoutes } from "./routes/services";
import { foodRoutes } from "./routes/food";
import { transportRoutes } from "./routes/transport";
import { accommodationRoutes } from "./routes/accommodation";
import { healthcareRoutes } from "./routes/healthcare";
import { jobRoutes } from "./routes/jobs";
import { communityRoutes } from "./routes/community";
import { uniqsnapRoutes } from "./routes/uniqsnap";
import { storageRoutes } from "./routes/storage";
import { paymentRoutes } from "./routes/payments";
import { notificationRoutes } from "./routes/notifications";
import { supportRoutes } from "./routes/support";
import { adminRoutes } from "./routes/admin";
import { comingSoonRoutes } from "./routes/comingSoon";

const app = new Hono<{ Bindings: Env; Variables: Variables }>();

app.use("*", logger());
app.use("*", cors({
  origin: (origin) => origin ?? "*",
  allowMethods: ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
  allowHeaders: ["Authorization", "Content-Type", "Idempotency-Key", "X-Firebase-AppCheck"],
  credentials: true,
}));

// Global error handler
app.onError((err, c) => {
  if (err instanceof HTTPException) {
    return c.json({ error: { code: "HTTP_ERROR", message: err.message } }, err.status);
  }
  const e = err as { code?: string; status?: number; message?: string; details?: unknown };
  const status = e.status ?? 500;
  const code = e.code ?? "INTERNAL_ERROR";
  const message = e.message ?? "Internal server error";
  if (status >= 500) console.error(err);
  return c.json({ error: { code, message, details: e.details } }, status as 400);
});

app.notFound((c) => c.json({ error: { code: "NOT_FOUND", message: "Route not found" } }, 404));

// Public routes
app.route("/health", healthRoutes);
app.route("/universities", universityRoutes); // GET public
app.route("/services", serviceRoutes);
app.route("/config", configRoutes);
app.route("/coming-soon", comingSoonRoutes);

// Authenticated routes
const authed = new Hono<{ Bindings: Env; Variables: Variables }>();
authed.use("*", authMiddleware);
authed.use("*", rateLimit({ windowSec: 60, max: 120, keyPrefix: "user" }));

authed.route("/me", userRoutes);
authed.route("/food", foodRoutes);
authed.route("/transport", transportRoutes);
authed.route("/accommodation", accommodationRoutes);
authed.route("/healthcare", healthcareRoutes);
authed.route("/jobs", jobRoutes);
authed.route("/community", communityRoutes);
authed.route("/uniqsnap", uniqsnapRoutes);
authed.route("/storage", storageRoutes);
authed.route("/payments", paymentRoutes);
authed.route("/notifications", notificationRoutes);
authed.route("/support", supportRoutes);

app.route("/api", authed);

// Admin routes (auth + role check inside)
const admin = new Hono<{ Bindings: Env; Variables: Variables }>();
admin.use("*", authMiddleware);
admin.use("*", rateLimit({ windowSec: 60, max: 60, keyPrefix: "admin" }));
admin.route("/", adminRoutes);
app.route("/admin", admin);

export default app;

// Scheduled (cron) handler
export async function scheduled(event: ScheduledEvent, env: Env, ctx: ExecutionContext) {
  const { handleScheduled } = await import("./scheduled/index");
  ctx.waitUntil(handleScheduled(event, env));
}

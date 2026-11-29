import { describe, expect, it } from "vitest";
import { Hono } from "hono";
import { cors } from "hono/cors";
import type { Env } from "../types";
import { resolveCorsOrigin } from "../security/cors";

const env = {
  ENVIRONMENT: "test",
  FIREBASE_PROJECT_ID: "uniqalbi-dev",
  FIREBASE_HOSTING_SITES: "uniqalbi-student-dev,uniqalbi-admin-dev,uniqalbi-provider-dev",
} as Env;

const app = new Hono<{ Bindings: Env }>();
app.use("*", cors({
  origin: (origin, c) => resolveCorsOrigin(origin, c.env as Env),
  allowMethods: ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
  allowHeaders: ["Authorization", "Content-Type", "Idempotency-Key", "X-Firebase-AppCheck"],
  credentials: true,
}));
app.get("/ping", (c) => c.text("pong"));

function preflight(origin: string) {
  return app.request("/ping", {
    method: "OPTIONS",
    headers: {
      Origin: origin,
      "Access-Control-Request-Method": "GET",
      "Access-Control-Request-Headers": "authorization,content-type,x-firebase-appcheck",
    },
  }, env);
}

describe("CORS preflight", () => {
  it.each([
    "https://uniqalbi-student-dev.web.app",
    "https://uniqalbi-admin-dev.web.app",
    "https://uniqalbi-provider-dev.firebaseapp.com",
    "http://localhost:5173",
  ])("reflects an allowlisted origin: %s", async (origin) => {
    const res = await preflight(origin);
    expect(res.status).toBe(204);
    expect(res.headers.get("access-control-allow-origin")).toBe(origin);
    expect(res.headers.get("access-control-allow-credentials")).toBe("true");
    expect(res.headers.get("access-control-allow-headers")?.toLowerCase()).toContain("authorization");
  });

  it("does not reflect an unknown origin", async () => {
    const res = await preflight("https://evil.example.com");
    expect(res.headers.get("access-control-allow-origin")).toBeNull();
  });
});

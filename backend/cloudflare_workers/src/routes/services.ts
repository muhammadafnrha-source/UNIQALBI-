// src/routes/services.ts
import { Hono } from "hono";
import type { Env, Variables } from "../types";

export const serviceRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

serviceRoutes.get("/", async (c) => {
  const url = `https://firestore.googleapis.com/v1/projects/${c.env.FIREBASE_PROJECT_ID}/databases/(default)/documents/service_categories?pageSize=100`;
  const res = await fetch(url);
  if (!res.ok) return c.json({ data: [] });
  const data = (await res.json()) as { documents?: unknown[] };
  return c.json({ data: data.documents ?? [] });
});

serviceRoutes.get("/university/:id", async (c) => {
  const id = c.req.param("id");
  // Query university_services by universityId
  const url = `https://firestore.googleapis.com/v1/projects/${c.env.FIREBASE_PROJECT_ID}/databases/(default)/documents:runQuery`;
  const res = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: "university_services" }],
        where: { fieldFilter: { field: { fieldPath: "universityId" }, op: "EQUAL", value: { stringValue: id } } },
        limit: 100,
      },
    }),
  });
  if (!res.ok) return c.json({ data: [] });
  const rows = (await res.json()) as { document?: unknown }[];
  return c.json({ data: rows.map((r) => r.document).filter(Boolean) });
});

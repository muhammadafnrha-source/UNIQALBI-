// Admin banner/announcement CRUD. All writes use the Worker service account
// and produce an immutable audit entry.
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables, AuthedUser } from "../types";
import { Errors } from "../types";
import { assertUniversityScope, requireAdminRoles } from "../middleware/auth";
import {
  auditMutation,
  createDocument,
  getDocument,
  listDocuments,
  patchDocument,
} from "../services/firestoreDocs";

type App = Hono<{ Bindings: Env; Variables: Variables }>;

const CONTENT_ROLES = [
  "super_admin",
  "platform_admin",
  "university_admin",
  "content_moderator",
] as const;

const bannerSchema = z.object({
  title: z.string().min(1).max(120),
  subtitle: z.string().max(200).optional(),
  imageUrl: z.string().url().max(1000),
  actionRoute: z.string().max(200).optional(),
  universityIds: z.array(z.string().min(1).max(128)).max(500).default([]),
  status: z.enum(["active", "inactive"]).default("active"),
  order: z.number().int().min(0).max(10000).default(0),
});

const announcementSchema = z.object({
  title: z.string().min(1).max(160),
  body: z.string().min(1).max(10000),
  universityIds: z.array(z.string().min(1).max(128)).max(500).default([]),
  status: z.enum(["draft", "published"]).default("draft"),
  publishedAt: z.string().datetime().optional(),
  expiresAt: z.string().datetime().optional(),
  priority: z.enum(["low", "normal", "high"]).default("normal"),
});

interface ContentConfig {
  collection: string;
  targetType: string;
  schema: z.AnyZodObject;
  inactiveStatus: string;
  fields: string[];
  publishedField?: string;
}

function allowedTargets(user: AuthedUser, universityIds: string[]): string[] {
  assertUniversityScope(user);
  const targets = [...new Set(universityIds)];
  if (user.universityId && user.role !== "super_admin" && user.role !== "platform_admin") {
    if (targets.length === 0 || !targets.includes(user.universityId)) {
      throw Errors.forbidden("Content must be scoped to your university");
    }
  }
  return targets;
}

function contentRoutes(config: ContentConfig): App {
  const routes: App = new Hono<{ Bindings: Env; Variables: Variables }>();
  routes.use("*", requireAdminRoles(...CONTENT_ROLES));

  routes.get("/", async (c) => {
    const status = c.req.query("status");
    const universityId = c.req.query("universityId");
    const user = c.get("user");
    assertUniversityScope(user, universityId ?? undefined);
    const docs = await listDocuments(c.env, `${config.collection}?pageSize=500`);
    const data = docs
      .filter((d) => !status || d.status === status)
      .filter((d) => !universityId || (d.universityIds ?? []).includes(universityId))
      .map((d) => ({ ...d, id: d.id || d.uid || "" }));
    return c.json({ data });
  });

  routes.get("/:id", async (c) => {
    const doc = await getDocument(c.env, `${config.collection}/${encodeURIComponent(c.req.param("id"))}`);
    if (!doc) throw Errors.notFound("Content not found");
    const targets = (doc.universityIds ?? []) as string[];
    for (const target of targets) assertUniversityScope(c.get("user"), target);
    return c.json({ data: doc });
  });

  routes.post("/", async (c) => {
    const user = c.get("user");
    const parsed = config.schema.safeParse(await c.req.json());
    if (!parsed.success) throw Errors.validation(`Invalid ${config.targetType}`, parsed.error.flatten());
    const body = parsed.data as Record<string, any>;
    const targets = allowedTargets(user, body.universityIds ?? []);
    const id = crypto.randomUUID();
    const now = new Date().toISOString();
    const values: Record<string, unknown> = { id, ...body, universityIds: targets, createdBy: user.uid, createdAt: now, updatedAt: now };
    if (config.publishedField && body.status === "published" && !body.publishedAt) {
      values.publishedAt = now;
    }
    await createDocument(c.env, config.collection, id, values);
    await auditMutation(c.env, user, `${config.targetType}.create`, config.targetType, id, {
      status: String(body.status ?? ""),
      universityIds: targets.join(","),
    });
    return c.json({ data: { id, ...body } }, 201);
  });

  routes.patch("/:id", async (c) => {
    const user = c.get("user");
    const id = c.req.param("id");
    const current = await getDocument(c.env, `${config.collection}/${encodeURIComponent(id)}`);
    if (!current) throw Errors.notFound("Content not found");
    for (const target of (current.universityIds ?? []) as string[]) {
      assertUniversityScope(user, target);
    }
    const parsed = (config.schema as z.AnyZodObject).partial().safeParse(await c.req.json());
    if (!parsed.success) throw Errors.validation(`Invalid ${config.targetType}`, parsed.error.flatten());
    const body = parsed.data as Record<string, any>;
    const values: Record<string, unknown> = { updatedBy: user.uid, updatedAt: new Date().toISOString() };
    for (const field of config.fields) {
      if (body[field] !== undefined) values[field] = body[field];
    }
    if (body.universityIds !== undefined) values.universityIds = allowedTargets(user, body.universityIds as string[]);
    if (config.publishedField && body.status === "published" && !current.publishedAt) {
      values.publishedAt = values.updatedAt;
    }
    await patchDocument(c.env, `${config.collection}/${encodeURIComponent(id)}`, values);
    await auditMutation(c.env, user, `${config.targetType}.update`, config.targetType, id, {
      fields: Object.keys(body).join(","),
    });
    return c.json({ data: { id, ...values } });
  });

  routes.delete("/:id", async (c) => {
    const user = c.get("user");
    const id = c.req.param("id");
    const current = await getDocument(c.env, `${config.collection}/${encodeURIComponent(id)}`);
    if (!current) throw Errors.notFound("Content not found");
    for (const target of (current.universityIds ?? []) as string[]) {
      assertUniversityScope(user, target);
    }
    await patchDocument(c.env, `${config.collection}/${encodeURIComponent(id)}`, {
      status: config.inactiveStatus,
      updatedBy: user.uid,
      updatedAt: new Date().toISOString(),
    });
    await auditMutation(c.env, user, `${config.targetType}.delete`, config.targetType, id);
    return c.json({ data: { id, status: config.inactiveStatus } });
  });

  return routes;
}

export const adminBannerRoutes = contentRoutes({
  collection: "banners",
  targetType: "banner",
  schema: bannerSchema,
  inactiveStatus: "inactive",
  fields: ["title", "subtitle", "imageUrl", "actionRoute", "status", "order"],
});

export const adminAnnouncementRoutes = contentRoutes({
  collection: "announcements",
  targetType: "announcement",
  schema: announcementSchema,
  inactiveStatus: "draft",
  fields: ["title", "body", "status", "publishedAt", "expiresAt", "priority"],
  publishedField: "publishedAt",
});

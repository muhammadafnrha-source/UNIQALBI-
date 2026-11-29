// src/routes/transport.ts
// Tenant-scoped transport catalogue and bookings. Reads and writes use the
// Worker service account; ownership/university are enforced server-side.
import { Hono } from "hono";
import { z } from "zod";
import type { Env, Variables } from "../types";
import { Errors } from "../types";
import { assertUniversityScope, ADMIN_ROLES } from "../middleware/auth";
import { privilegedFetch } from "../services/firestore";

export const transportRoutes = new Hono<{ Bindings: Env; Variables: Variables }>();

function isPlatform(role: string): boolean {
  return role === "super_admin" || role === "platform_admin";
}

function isAdmin(role: string): boolean {
  return (ADMIN_ROLES as readonly string[]).includes(role);
}

function where(filters: any[]): Record<string, unknown> | undefined {
  if (filters.length === 0) return undefined;
  return filters.length === 1
    ? filters[0]
    : { compositeFilter: { op: "AND", filters } };
}

async function query(env: Env, structuredQuery: Record<string, unknown>): Promise<any[]> {
  const res = await privilegedFetch(env, ":runQuery", {
    method: "POST",
    body: JSON.stringify({ structuredQuery }),
  });
  if (!res.ok) return [];
  const rows = (await res.json()) as { document?: any }[];
  return rows.map((r) => r.document).filter(Boolean);
}

transportRoutes.get("/routes", async (c) => {
  const user = c.get("user");
  const universityId = c.req.query("universityId");
  assertUniversityScope(user, universityId ?? undefined);
  const docs = await query(c.env, {
    from: [{ collectionId: "transport_routes" }],
    limit: 100,
  });
  const data = docs.filter((d) => {
    const scoped = d.fields?.universityId?.stringValue as string | undefined;
    if (!scoped) return true; // campus-wide route
    if (isPlatform(user.role)) return !universityId || universityId === scoped;
    return scoped === (universityId ?? user.universityId);
  });
  return c.json({ data });
});

transportRoutes.get("/schedules", async (c) => {
  const user = c.get("user");
  const routeId = c.req.query("routeId");
  const universityId = c.req.query("universityId");
  assertUniversityScope(user, universityId ?? undefined);
  const docs = await query(c.env, {
    from: [{ collectionId: "transport_schedules" }],
    limit: 100,
  });
  const data = docs
    .filter((d) => !routeId || d.fields?.routeId?.stringValue === routeId)
    .filter((d) => {
      const scoped = d.fields?.universityId?.stringValue as string | undefined;
      if (!scoped) return true;
      if (isPlatform(user.role)) return !universityId || universityId === scoped;
      return scoped === (universityId ?? user.universityId);
    });
  return c.json({ data });
});

const bookingSchema = z.object({
  scheduleId: z.string().min(1).max(128),
  seats: z.array(z.number().int().min(1)).min(1).max(10),
  universityId: z.string().min(1).max(128),
});

transportRoutes.post("/bookings", async (c) => {
  const user = c.get("user");
  const parsed = bookingSchema.safeParse(await c.req.json());
  if (!parsed.success) throw Errors.validation("Invalid booking", parsed.error.flatten());
  const body = parsed.data;
  assertUniversityScope(user, body.universityId);

  const schedRes = await privilegedFetch(c.env, `transport_schedules/${encodeURIComponent(body.scheduleId)}`);
  if (!schedRes.ok) throw Errors.notFound("Schedule not found");
  const sched = (await schedRes.json()) as any;
  const f = sched.fields ?? {};
  const capacity = parseInt(f.seatCapacity?.integerValue ?? "0", 10);
  const booked = parseInt(f.bookedSeats?.integerValue ?? "0", 10);
  const fare = parseInt(f.fareMinor?.integerValue ?? "0", 10);
  const scheduleUniversity = f.universityId?.stringValue as string | undefined;
  if (scheduleUniversity && scheduleUniversity !== body.universityId) {
    throw Errors.validation("Schedule does not belong to the requested university");
  }

  // Do not allow double-booking seats on an active booking for this schedule.
  const existing = await query(c.env, {
    from: [{ collectionId: "transport_bookings" }],
    where: {
      fieldFilter: { field: { fieldPath: "scheduleId" }, op: "EQUAL", value: { stringValue: body.scheduleId } },
    },
    limit: 100,
  });
  const taken = new Set<number>();
  for (const doc of existing) {
    const status = doc.fields?.status?.stringValue;
    if (status !== "confirmed" && status !== "pending") continue;
    for (const seat of doc.fields?.seats?.arrayValue?.values ?? []) {
      taken.add(Number(seat.integerValue));
    }
  }
  if (body.seats.some((seat) => taken.has(seat))) throw Errors.conflict("Seat already booked");
  if (booked + body.seats.length > capacity) throw Errors.validation("Not enough seats");

  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const totalMinor = fare * body.seats.length;
  const bookingDoc = {
    fields: {
      id: { stringValue: id },
      universityId: { stringValue: body.universityId },
      studentId: { stringValue: user.uid },
      scheduleId: { stringValue: body.scheduleId },
      seats: { arrayValue: { values: body.seats.map((s) => ({ integerValue: String(s) })) } },
      totalMinor: { integerValue: String(totalMinor) },
      currency: { stringValue: "LKR" },
      status: { stringValue: "confirmed" },
      paymentStatus: { stringValue: "unpaid" },
      qrCode: { stringValue: id },
      createdAt: { timestampValue: now },
      updatedAt: { timestampValue: now },
    },
  };
  const res = await privilegedFetch(c.env, `transport_bookings?documentId=${id}`, {
    method: "POST",
    body: JSON.stringify(bookingDoc),
  });
  if (!res.ok) throw Errors.internal("Failed to create booking");

  const newBooked = booked + body.seats.length;
  await privilegedFetch(
    c.env,
    `transport_schedules/${encodeURIComponent(body.scheduleId)}?updateMask.fieldPaths=bookedSeats&updateMask.fieldPaths=updatedAt`,
    {
      method: "PATCH",
      body: JSON.stringify({
        fields: { bookedSeats: { integerValue: String(newBooked) }, updatedAt: { timestampValue: now } },
      }),
    },
  );

  return c.json({ data: { id, totalMinor, currency: "LKR", status: "confirmed", qrCode: id } }, 201);
});

transportRoutes.get("/bookings", async (c) => {
  const user = c.get("user");
  const requestedUniversityId = c.req.query("universityId");
  assertUniversityScope(user, requestedUniversityId ?? undefined);
  const filters: any[] = [];
  if (!isPlatform(user.role)) {
    const scope = requestedUniversityId ?? user.universityId;
    if (scope) {
      filters.push({
        fieldFilter: { field: { fieldPath: "universityId" }, op: "EQUAL", value: { stringValue: scope } },
      });
    }
    if (!isAdmin(user.role)) {
      filters.push({
        fieldFilter: { field: { fieldPath: "studentId" }, op: "EQUAL", value: { stringValue: user.uid } },
      });
    }
  } else if (requestedUniversityId) {
    filters.push({
      fieldFilter: { field: { fieldPath: "universityId" }, op: "EQUAL", value: { stringValue: requestedUniversityId } },
    });
  }
  const docs = await query(c.env, {
    from: [{ collectionId: "transport_bookings" }],
    ...(where(filters) ? { where: where(filters) } : {}),
    orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
    limit: 50,
  });
  return c.json({ data: docs });
});

transportRoutes.post("/bookings/:id/cancel", async (c) => {
  const user = c.get("user");
  const id = c.req.param("id");
  const res = await privilegedFetch(c.env, `transport_bookings/${encodeURIComponent(id)}`);
  if (!res.ok) throw Errors.notFound("Booking not found");
  const doc = (await res.json()) as any;
  const f = doc.fields ?? {};
  const owner = f.studentId?.stringValue === user.uid;
  if (!owner && !isAdmin(user.role)) throw Errors.forbidden();
  const universityId = f.universityId?.stringValue as string | undefined;
  if (universityId) assertUniversityScope(user, universityId);
  const status = f.status?.stringValue as string | undefined;
  if (status === "cancelled" || status === "completed" || status === "expired") {
    throw Errors.validation(`Cannot cancel a ${status} booking`);
  }

  const now = new Date().toISOString();
  const url = `transport_bookings/${encodeURIComponent(id)}?updateMask.fieldPaths=status&updateMask.fieldPaths=updatedAt`;
  const r = await privilegedFetch(c.env, url, {
    method: "PATCH",
    body: JSON.stringify({
      fields: { status: { stringValue: "cancelled" }, updatedAt: { timestampValue: now } },
    }),
  });
  if (!r.ok) throw Errors.internal("Failed to cancel");

  // Release the seats on best-effort basis so capacity stays consistent.
  const scheduleId = f.scheduleId?.stringValue as string | undefined;
  const seats = (f.seats?.arrayValue?.values ?? []) as any[];
  if (scheduleId && seats.length > 0) {
    const schedRes = await privilegedFetch(c.env, `transport_schedules/${encodeURIComponent(scheduleId)}`);
    if (schedRes.ok) {
      const sched = (await schedRes.json()) as any;
      const current = parseInt(sched.fields?.bookedSeats?.integerValue ?? "0", 10);
      const next = Math.max(0, current - seats.length);
      await privilegedFetch(
        c.env,
        `transport_schedules/${encodeURIComponent(scheduleId)}?updateMask.fieldPaths=bookedSeats&updateMask.fieldPaths=updatedAt`,
        {
          method: "PATCH",
          body: JSON.stringify({
            fields: { bookedSeats: { integerValue: String(next) }, updatedAt: { timestampValue: now } },
          }),
        },
      );
    }
  }
  return c.json({ data: { id, status: "cancelled" } });
});

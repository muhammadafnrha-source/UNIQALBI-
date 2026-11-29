# UniQalbi — API Specification (Cloudflare Workers / Hono)

Base URL: `https://uniqalbi-api.uniqalbi.workers.dev` (live dev Worker; `https://api.uniqalbi.<env>.workers.dev` is the future custom-domain form). Source default remains `http://localhost:8787`. All requests over HTTPS in deployed environments; web builds inject the live URL with `--dart-define=API_BASE_URL=…`. The authoritative cross-app shapes are in `docs/platform_contracts_v2.md`.

## Authentication

- Client sends `Authorization: Bearer <Firebase ID token>`.
- Workers verify token, extract `uid`, load user + role from Firestore.
- App Check token via `X-Firebase-AppCheck` header when available.

## Conventions

- JSON request/response. Errors: `{ error: { code, message, details? } }`.
- Pagination: cursor-based. Query params `limit` (default 20, max 100), `cursor` (opaque). Response `{ data, nextCursor }`.
- Monetary values: integer minor units (LKR cents).
- Timestamps: ISO 8601 UTC.
- Idempotency: `Idempotency-Key` header for POST create/payment.

## Rate Limits

Per IP + per user; returns 429 with `Retry-After`.

## Route Groups

### Auth / Users
- `POST /auth/register` — create user profile after Firebase signup (idempotent).
- `GET /me` — current user profile.
- `PATCH /me` — update allowed fields.
- `POST /me/delete-request` — account deletion workflow.
- `GET /users/:id` (admin) — user detail.
- `PATCH /users/:id` (admin) — update role/status/university.
- `POST /users/:id/suspend` (admin).

### Universities
- `GET /universities` — public list (search, pagination).
- `GET /universities/:id`
- `POST /admin/universities` (super admin) create.
- `PATCH /admin/universities/:id`
- `POST /admin/universities/:id/services` configure.
- `GET /universities/:id/config`

### App Config / Remote Config
- `GET /config/app` — app branding/theme/login/dashboard config.
- `GET /config/university/:id`
- `PUT /admin/config/:key` — validated config update with versioning/rollback.

### Service Categories
- `GET /services`
- `POST/PATCH/DELETE /admin/services` (super admin).

### Food
- `GET /food/vendors` (filters: universityId, type, search)
- `GET /food/vendors/:id`
- `GET /food/items` (vendorId, category, search, pagination)
- `GET /food/items/:id`
- `POST /food/orders` — create order (validates prices, computes totals, idempotent).
- `GET /food/orders/:id`
- `GET /food/orders` (student: own; vendor/admin: scoped)
- `PATCH /food/orders/:id/status` (vendor/admin validated transition)
- `POST /food/orders/:id/cancel`
- `POST /food/orders/:id/collect` (collection point manager verifies QR)
- `POST /admin/food/items`, `PATCH`, `DELETE`
- `POST /admin/food/categories`
- `POST /admin/vendors/:id/approve`

### Transportation
- `GET /transport/routes`, `/schedules`, `/providers`
- `POST /transport/bookings` (transactional seat reservation)
- `GET /transport/bookings/:id`
- `POST /transport/bookings/:id/cancel`
- `POST /admin/transport/*` CRUD providers/drivers/vehicles/routes/schedules

### Accommodation
- `GET /accommodation/listings` (filters)
- `GET /accommodation/listings/:id`
- `POST /accommodation/requests`
- `POST /admin/accommodation/listings/:id/approve|reject|feature`

### Healthcare
- `GET /healthcare/providers`, `/listings`
- `POST /healthcare/appointments`
- `PATCH /healthcare/appointments/:id`
- `POST /admin/healthcare/providers/:id/verify`

### Jobs
- `GET /jobs` (filters)
- `GET /jobs/:id`
- `POST /jobs/:id/apply` (multipart CV)
- `GET /jobs/applications` (employer: own listings; student: own)
- `POST /admin/jobs/:id/approve|reject`

### Community
- `GET /community/feed` (scope, universityId, cursor)
- `POST /community/posts` (text/media)
- `GET /community/posts/:id`
- `POST /community/posts/:id/like`, `/comments`
- `DELETE /community/posts/:id` (author or moderator)
- `POST /community/reports`
- `POST /admin/community/*` moderation

### UniqSnap
- `POST /uniqsnap/upload-auth` — returns presigned R2 PUT URL + key (validates limits).
- `POST /uniqsnap` — create snap metadata after upload (status sent).
- `GET /uniqsnap/inbox` — list snaps for recipient (metadata only, no media URL).
- `POST /uniqsnap/:id/open` — atomic claim; returns short-lived viewing session + signed GET URL.
- `POST /uniqsnap/:id/view-end` — client callback; triggers deletion (idempotent).
- `POST /uniqsnap/:id/report` — abuse report.
- Admin: `GET /admin/uniqsnap/usage`, `POST /admin/uniqsnap/:id/retry-deletion`, config.

### Payments
- `POST /payments/intent` — create payment record (idempotent).
- `POST /webhooks/payment/:provider` — verified webhook.
- `GET /payments/:id`
- `POST /admin/refunds`

### Notifications
- `GET /notifications` (user inbox)
- `PATCH /notifications/:id/read`
- `POST /admin/notifications/send` (targeted, scheduled)
- `POST /admin/notifications/templates`

### Support
- `POST /support/tickets`
- `GET /support/tickets` (own; admin: all scoped)
- `POST /support/tickets/:id/messages`
- `PATCH /admin/support/tickets/:id` (assign/status)

### Analytics / Reports (admin)
- `GET /admin/analytics/summary`
- `GET /admin/reports/:type` (filters, export CSV/PDF)
- `GET /admin/audit-logs`

### Storage
- `POST /storage/upload-auth` — presigned PUT for general uploads (validates).
- `DELETE /storage/:key` (owner/admin, validated).
- `GET /storage/signed-url/:key` — short-lived GET for private objects.

### Coming Soon
- `GET /coming-soon/:key` — page content.
- `POST /coming-soon/:key/waitlist` — register.

### Health
- `GET /health` — liveness.

## v2 Platform Endpoints (authoritative client shapes)

### Provider accounts and listings
- `GET /admin/providers` — list provider profiles.
- `POST /admin/providers` — create Firebase Auth user with an admin-supplied temporary password, set `{role:'provider', universityId, serviceCategoryKeys}` claims, write `users/{uid}` + `provider_profiles/{uid}`. Passwords are never stored in Firestore.
- `PATCH /admin/providers/:uid` — assign categories/university, approve, suspend or enable.
- `POST /admin/providers/:uid/reset-password` — mints a one-time password response.
- `DELETE /admin/providers/:uid` — disables Auth user and marks profile `disabled`.
- `GET /api/provider/me`, `GET /api/provider/listings`.
- `POST /api/provider/listings` — plain JSON; creates `approvalStatus='pending'`.
- `PATCH /api/provider/listings` — `id` in the JSON body; content edits reset moderation to pending.
- `DELETE /api/provider/listings?id=…` — soft delete (`approvalStatus='removed'`).

Provider routes require role `provider`, matching claims/Firestore role, university match, and `provider_profiles/{uid}.status='active'` + `approved=true`; assigned `serviceCategoryKeys` constrain every write.

### Admin content
- `GET|POST /admin/banners`, `PATCH|DELETE /admin/banners/:id`.
- `GET|POST /admin/announcements`, `PATCH|DELETE /admin/announcements/:id`.
- Banner fields: `title`, `subtitle`, `imageUrl`, `actionRoute`, `universityIds[]` (empty = global), `status`, `order`.
- Announcement fields: `title`, `body`, `universityIds[]`, `status`, `publishedAt`, `expiresAt`, `priority`.

### Unified listings and moderation
- `GET /admin/listings?universityId&approvalStatus&serviceKey&search`
- `POST /admin/listings` (create, always pending), `PATCH /admin/listings` with `id` in body, `DELETE /admin/listings/:id`.
- `PATCH /admin/listings/:id` accepts `action: approve|reject|disable|remove`.
- `GET|PATCH /admin/moderation/{queue}` where queue is `posts|comments|reports|uniqsnap`; filters `status`, `universityId`; actions send `{action, targetId, notes, assignedTo}`.
- `POST /admin/uniqsnap/:id/hide|restrict|remove`.

### Roles, config, catalogs, storage
- `GET /admin/roles` → `{data:[…]}`; `PATCH /admin/roles` with `{userId, role, permissions}` (privileged roles require super admin).
- `GET /admin/config/:key` → `{values:{…}}` or raw Firestore fields; `PUT /admin/config/:key` accepts a raw `values` object; `GET /admin/config/keys` optional.
- `GET /admin/seed` (idempotent) seeds 9 `service_categories` and the 5 exact `food_categories`.
- `POST /api/storage/upload-auth` returns `{uploadUrl, publicUrl, key, bucket}`; strict key prefixes: `banners/{uid}/{uuid}.ext`, `products/{uid}/{uuid}.ext`, `profiles/{uid}/{uuid}.ext`, `community/{universityId}/{uid}/{uuid}.ext`, `uniqsnap/{uid}/{uuid}.ext`. Presigned PUTs must be sent without Firebase `Authorization` headers.
- `GET /media/:bucket/:key` serves public/community objects when no CDN base URL is configured.
- `GET|PATCH /api/notifications/preferences`, `PATCH /api/notifications/:id/read` (also handles legacy broadcasts), `POST /api/community/posts/:id/reactions`.

All v2 mutations write immutable `audit_logs` entries. Every list response uses `{data:[…]}`.

## Error Codes

`UNAUTHORIZED`, `FORBIDDEN`, `NOT_FOUND`, `VALIDATION_ERROR`, `CONFLICT`, `RATE_LIMITED`, `PAYMENT_FAILED`, `INSUFFICIENT_STOCK`, `SEAT_UNAVAILABLE`, `SNAP_ALREADY_VIEWED`, `SNAP_EXPIRED`, `INTERNAL_ERROR`.

## Webhooks

Payment provider webhooks verified by signature; processed idempotently; return 200 quickly, async processing via Workers (no queue in free tier — process inline with timeout safeguards; document if queue needed).

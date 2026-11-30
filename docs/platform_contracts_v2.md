# UniQalbi Platform Contracts v2

This is the single source of truth for cross-app data and API contracts. All apps
write privileged data through the Cloudflare Worker; clients read realtime data
through Firestore `snapshots()` where the rules permit it. No polling/cache TTL
is used for admin-to-student synchronization.

## Roles

- Student: `student`
- Provider: `provider` (must also have `provider_profiles/{uid}.status = active`
  and `approved = true`)
- Admin roles: `super_admin`, `platform_admin`, `university_admin`,
  `operations_manager`, `finance_manager`, `content_moderator`,
  `customer_support_agent`.
- Restricted orders staff: `orders_admin`. This role is deliberately **not** in
  the admin role set: it can only call the unified orders endpoints. It must be
  assigned by a super admin with a mandatory `universityId` and cannot be
  assigned through the generic admin user routes by other admins.

Backend role guards must use these exact strings. Provider/admin UI must not
trust client claims for authorization; every mutating Worker route re-checks
role, status and university scope. Suspended/disabled profiles are rejected by
the auth middleware even when their token is still valid.

## Firestore collections

### `service_categories/{id}` (public read, platform-admin write)
Fields: `id`, `key`, `name`, `description`, `icon`, `order`, `status`.

Supported `key` values and student destinations:

| key | route |
| --- | --- |
| `food` | `/food` |
| `transport` | `/transport` |
| `accommodation` or `housing` | `/accommodation` |
| `healthcare` or `health` | `/healthcare` |
| `jobs` | `/jobs` |
| `community` | `/community` |
| `uniqsnap` | `/uniqsnap/camera` |
| `kalbi_ai` | `/coming-soon/kalbi_ai` |
| `drone_delivery` | `/coming-soon/drone_delivery` |

Unknown active keys route to `/coming-soon/{key}`.

### `food_categories/{id}` (public read, admin write)
Fields: `id`, `key`, `name`, `order`, `status`. Seed IDs/keys: `breakfast`,
`lunch`, `evening_snacks`, `dinner`, `others`. There is deliberately no `All`
category. Student and provider pickers read this collection live.

### `service_listings/{id}` (public read only when approved/available; Worker write)
Fields: `id`, `serviceKey`, `providerId`, `vendorId`, `universityId`,
`categoryId`, `title`, `description`, `imageUrl`, `originalPriceMinor`,
`offerPriceMinor?`, `priceMinor`, `currency`, `available`,
`approvalStatus` (`pending|approved|rejected|disabled|removed`), `status`,
detail fields (`ingredients`, `allergens`, `variations`, `addons`, `stock`,
`prepTimeMinutes`, `mealSchedule`), `createdAt`, `updatedAt`.

`priceMinor` is always derived by the Worker:
`offerPriceMinor ?? originalPriceMinor`. `originalPriceMinor` must be in
`1..100000000`; a supplied offer must be `> 0` and `<= originalPriceMinor`.
Clients never send `universityId` when creating provider listings — the Worker
derives it from `users/{uid}` / the provider profile. Admin listing create and
update accept the same pricing/detail fields and apply the same derivation.

Student queries must include `serviceKey`, `universityId`,
`approvalStatus == approved`, `available == true`. Food screens use
`serviceKey == food` and `categoryId` for the meal chips. Provider writes always
create `pending`; admin approval sets `approved`. Price/currency are validated
by the Worker.

### `banners/{id}` (public read when active; admin write)
Fields: `id`, `title`, `subtitle`, `imageUrl`, `actionRoute`, `universityIds`
(empty means all universities), `status` (`active|inactive`), `order`,
`createdAt`, `updatedAt`.

### `announcements/{id}` (public read when published; admin write)
Fields: `id`, `title`, `body`, `universityIds` (empty means all), `status`
(`draft|published`), `publishedAt`, `expiresAt`, `priority`, `createdAt`,
`updatedAt`.

### `provider_profiles/{uid}` (owner/admin read via Worker; Worker write)
Fields: `uid`, `email`, `displayName`, `phone`, `universityId`,
`serviceCategoryKeys`, `serviceCategoryIds`, `status`, `approved`, `createdBy`,
`createdAt`, `updatedAt`.

### `users/{uid}`
Role, status, university, provider category assignments and profile fields live
here. Students may patch only `displayName`, `phone`, `photoUrl`, `address`,
`emergencyContact`, faculty/department/degree IDs and `academicYear` through
`/api/me`. Role/status/claims are Worker/admin-only.

### Community
`community_posts`, `community_comments`, `community_reports`,
`community_reactions`. Reads are university-scoped by `universityId`; writes go
through `/api/community` so author, university and parent post are validated.
Posts/comments carry `authorDisplayName` (trimmed, max 80, fallback `Student`)
and nullable `authorPhotoUrl`, resolved from `users/{authorId}` by the Worker.
Request bodies may not set these fields. A successful `PATCH /api/me` syncs
cached author name/photo into all posts/comments authored by that uid.

### Notifications
`notifications/{id}` has `userId`, `title`, `body`, `type`, `route`, `targetId`,
`read`, `createdAt`. Broadcast notifications must be materialized per user (or
read through a dedicated global query) so the inbox never silently drops them.

## Worker endpoints

### Public
- `GET /services`, `GET /universities`, `GET /config`, `GET /coming-soon`.

### Authenticated (`/api`)
- Existing `/me`, `/food`, `/transport`, `/accommodation`, `/healthcare`,
  `/jobs`, `/community`, `/uniqsnap`, `/storage`, `/payments`,
  `/notifications`, `/support`.
- `GET /api/provider/me`, `GET|POST|PATCH|DELETE /api/provider/listings`
  (provider role, assigned-category and university enforcement).
- `GET /api/provider/orders?serviceKey=&status=&limit=100`,
  `PATCH /api/provider/orders/:collection/:id/status`,
  `POST /api/provider/orders/:collection/:id/archive`. Provider order reads
  are forced to the provider profile uid and university; archived/hidden orders
  are excluded.
- `PATCH /api/me` additionally supports `photoUrl = null` for avatar removal.
- `GET /api/notifications` and `PATCH /api/notifications/:id/read`.
- Food order items persist `variationId`, `addonIds`, `specialInstructions`,
  `originalPriceMinor`, `offerPriceMinor` and `unitPriceMinor`;
  `pricingSnapshot` contains the real computed item prices and totals. Order
  creation is limited to `student` and `provider` roles.

### Admin (`/admin`)
- Existing university, structure, user, service, order, pricing, moderation,
  notification, UniqSnap, storage, audit and config routes.
- `GET|POST|PATCH|DELETE /admin/providers` — create Auth user with credentials,
  assign categories/university, approve/suspend/disable, reset password.
- `GET|POST|PATCH|DELETE /admin/banners`.
- `GET|POST|PATCH|DELETE /admin/announcements`.
- `GET|PATCH|POST /admin/listings` — unified listing review, edit, approve,
  reject, disable, remove.
- `GET|PATCH /admin/roles` — role/permission management; super-admin only for
  privileged roles.
- `GET /admin/orders?serviceKey=&universityId=&status=&categoryId=&limit=100`
  returns `{ data: [orderSummary], meta: { universityId } }` across
  `food_orders` (food), `transport_bookings` (transport),
  `accommodation_requests` (accommodation), `medical_appointments` (healthcare)
  and `job_applications` (jobs). Scoped roles (including `orders_admin`) are
  forced to their own university; only super/platform admins may omit
  `universityId` to see all tenants. Archived orders are excluded unless
  `includeArchived=true`.
- `PATCH /admin/orders/:collection/:id/status` validates transitions and writes
  only status/audit fields. `POST /admin/orders/:collection/:id/archive` sets
  `archivedAt`, `archivedBy`, `hiddenForAdmin` (soft archive only).
- `POST /admin/orders-admins` (super admin only) creates an Auth user with
  claims `{ role: 'orders_admin', universityId, permissions: [], status: 'active' }`,
  mirrors `users/{uid}`, audits, and returns the temporary password exactly once.
  `GET|PATCH /admin/orders-admins[/:uid]` and
  `POST /admin/orders-admins/:uid/reset-password` manage the lifecycle.
- Expanded moderation queues for posts, comments, reports and UniqSnap.

All mutations write an immutable `audit_logs` entry.

## Realtime rules

Clients listen directly to Firestore for: universities, current user doc,
service categories, food categories, approved service listings, banners,
announcements, same-university community posts/comments, own notifications and
own UniqSnap inbox. Firestore rules must allow these reads and deny client
writes to privileged/audit/config/listing status fields. Worker writes use the
service account.

## Uploads

Use `/api/storage/upload-auth` with a strict key prefix:
- `banners/{uid}/{uuid}.{ext}` → `public`
- `products/{uid}/{uuid}.{ext}` → `public`
- `profiles/{uid}/{uuid}.{ext}` → `public`
- `community/{universityId}/{uid}/{uuid}.{ext}` → `community`
- `uniqsnap/{uid}/{uuid}.{ext}` → `ephemeral`

Key prefixes are validated server-side against the authenticated uid and
university. Public image URLs are returned to clients and stored in Firestore.

## Status fields

Use exactly `status` for lifecycle (`active`, `inactive`, `pending`,
`approved`, `rejected`, `disabled`, `removed`, `published`, `draft`) and
`approvalStatus` for moderation on listings. Availability is `available` bool.

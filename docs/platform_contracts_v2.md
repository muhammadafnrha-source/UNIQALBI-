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

Backend role guards must use these exact strings. Provider/admin UI must not
trust client claims for authorization; every mutating Worker route re-checks
role, status and university scope.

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
`categoryId`, `title`, `description`, `imageUrl`, `priceMinor`, `currency`,
`available`, `approvalStatus` (`pending|approved|rejected|disabled|removed`),
`status`, `createdAt`, `updatedAt`.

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
- `PATCH /api/me` additionally supports `photoUrl = null` for avatar removal.
- `GET /api/notifications` and `PATCH /api/notifications/:id/read`.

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

# UniQalbi — Database Schema (Firestore)

All collections live in Firestore. Monetary values stored as integer minor units (LKR cents). Timestamps are server-generated (`FieldValue.serverTimestamp()`). Every record includes `id`, `createdAt`, `updatedAt`; tenant-scoped records include `universityId`.

## Core Collections

### users
```
{
  id, email, displayName, photoUrl, phone,
  role: "student" | "provider" | "orders_admin" | "super_admin" | ...,
  universityId, campusId, facultyId, departmentId, degreeProgrammeId,
  studentId, academicYear,
  address, emergencyContact,
  verificationStatus: "unverified"|"pending"|"verified"|"rejected",
  status: "active"|"suspended"|"deleted",
  createdAt, updatedAt, lastLoginAt
}
```

### universities
```
{ id, name, slug, logoUrl, bannerUrl, description, location {lat,lng,address},
  contact {phone,email,website}, emailDomains[], status, settings{}, createdAt, updatedAt }
```

### campuses
```
{ id, universityId, name, code, location, status, createdAt, updatedAt }
```

### faculties / departments / degree_programmes
```
{ id, universityId, name, code, status, createdAt, updatedAt }
```

### roles / permissions
```
roles: { id, name, description, permissions[], isSystem, createdAt }
permissions: { id, key, category, description }
user_roles (subcollection or array on user): { userId, roleId, universityId, assignedBy, createdAt }
```

### user_verifications
```
{ id, userId, universityId, type, documentUrls[], status, reviewedBy, reviewedAt, notes, createdAt, updatedAt }
```

## Configuration

### service_categories
```
{ id, key, name, description, icon, bannerUrl, order, status, createdAt, updatedAt }
```

### university_services
```
{ id, universityId, serviceCategoryId, status, priceConfig{}, schedule{}, createdAt, updatedAt }
```

### app_config / university_config / login_config / dashboard_config
```
{ id, scope ("global"|"university"), universityId?, key, value, version, publishedAt, createdAt, updatedAt }
```

## Vendors & Food

### vendors
```
{ id, userId, universityId, type ("restaurant"|"homemade"|"cafe"), name, logoUrl, bannerUrl,
  description, status, ratingAvg, ratingCount, commissionRate, createdAt, updatedAt }
```

### food_categories
```
{ id, universityId?, vendorId?, name, icon, order, status, createdAt }
```

### food_items
```
{ id, vendorId, universityId, categoryId, name, description, imageUrl, thumbnailUrl,
  priceMinor, promoPriceMinor?, ingredients[], allergens[], variations[], addons[],
  availability, stock, prepTimeMinutes, mealSchedule[], status, createdAt, updatedAt }
```

### food_menus
```
{ id, vendorId, universityId, name, items[], schedule{}, status, createdAt, updatedAt }
```

### food_orders
```
{ id, universityId, studentId, vendorId, serviceKey: "food", categoryId?,
  items[{ foodItemId, name, quantity, variationId?, addonIds[], specialInstructions?,
          originalPriceMinor, offerPriceMinor?, unitPriceMinor, lineTotalMinor }],
  subtotalMinor, chargesMinor, discountMinor, totalMinor, currency, status, paymentStatus, paymentMethod,
  collectionPointId?, deliveryAddress?, scheduledAt?, pricingSnapshot{
    computedAt, currency, items[], subtotalMinor, chargesMinor, discountMinor, totalMinor
  }, notes, createdAt, updatedAt,
  archivedAt?, archivedBy?, hiddenForAdmin?, hiddenForProvider? }
```

### collection_points
```
{ id, universityId, name, location, managerIds[], hours{}, status, createdAt, updatedAt }
```

## Transportation

### transport_providers
```
{ id, userId, universityId, name, status, commissionRate, createdAt, updatedAt }
```

### drivers
```
{ id, providerId, userId, name, licenseUrl, status, createdAt, updatedAt }
```

### vehicles
```
{ id, providerId, type, plateNumber, capacity, photos[], status, createdAt, updatedAt }
```

### transport_routes
```
{ id, universityId, providerId, origin, destination, stops[], distanceKm, status, createdAt, updatedAt }
```

### transport_schedules
```
{ id, routeId, vehicleId, driverId, departureAt, arrivalAt, seatCapacity, bookedSeats, fareMinor, status, createdAt, updatedAt }
```

### transport_bookings
```
{ id, universityId, studentId, scheduleId, seats[], totalMinor, status, paymentStatus, qrCode, createdAt, updatedAt }
```

## Accommodation

### accommodation_providers
```
{ id, userId, universityId, name, status, createdAt, updatedAt }
```

### accommodation_listings
```
{ id, providerId, universityId, type, title, description, images[], facilities[], priceMinor (monthly),
  availability, distanceKm, location, status, featured, createdAt, updatedAt }
```

### accommodation_requests
```
{ id, listingId, studentId, universityId, status, message, createdAt, updatedAt }
```

## Healthcare

### healthcare_providers
```
{ id, userId, type ("hospital"|"clinic"|"pharmacy"|"doctor"), name, credentials[], status, createdAt, updatedAt }
```

### medical_listings
```
{ id, providerId, universityId, category, title, description, images[], status, createdAt, updatedAt }
```

### medical_appointments
```
{ id, studentId, providerId, universityId, scheduledAt, status, feeMinor, notes, createdAt, updatedAt }
```

## Jobs

### employers
```
{ id, userId, companyName, logoUrl, verificationDocs[], status, createdAt, updatedAt }
```

### job_listings
```
{ id, employerId, universityId?, type, title, description, category, location, salaryRange, deadline, status, featured, createdAt, updatedAt }
```

### job_applications
```
{ id, jobId, studentId, universityId, cvUrl, coverLetter, status, createdAt, updatedAt }
```

## Community

### community_posts
```
{ id, authorId, authorDisplayName, authorPhotoUrl?, universityId?,
  scope ("university"|"global"), type ("text"|"image"|"video"|"poll"),
  content, mediaUrls[], hashtags[], mentions[], likeCount, commentCount, status, pinned, createdAt, updatedAt }
```

### community_comments
```
{ id, postId, parentId?, authorId, authorDisplayName, authorPhotoUrl?,
  content, likeCount, status, createdAt, updatedAt }
```
`authorDisplayName`/`authorPhotoUrl` are Worker-resolved from `users/{authorId}`
and never accepted from client request bodies; `PATCH /api/me` refreshes them.

### community_reports
```
{ id, targetType, targetId, reporterId, reason, details, status, reviewedBy, createdAt, updatedAt }
```

### user_follows
```
{ id: "{followerId}_{followeeId}", followerId, followeeId, createdAt }
```

### user_blocks
```
{ id: "{blockerId}_{blockedId}", blockerId, blockedId, createdAt }
```

## UniqSnap

### uniqsnaps
```
{ id, senderId, recipientId, universityId?, mediaType ("photo"|"video"), r2Key, thumbnailKey?,
  sizeBytes, durationSec?, status, expiresAt, viewedAt?, deletionStatus, createdAt, updatedAt }
```

### snap_view_sessions
```
{ id, snapId, recipientId, startedAt, expiresAt, endedAt?, status, createdAt }
```

### media_assets
```
{ id, ownerType, ownerId, r2Key, bucket, sizeBytes, mimeType, status, createdAt }
```

### deletion_jobs
```
{ id, targetType, targetKey, reason, attempts, status, nextRetryAt, createdAt, updatedAt }
```

## Payments

### payments
```
{ id, userId, universityId, referenceType, referenceId, amountMinor, currency, method, provider, providerTxnId,
  status, webhookVerified, createdAt, updatedAt }
```

### transactions
```
{ id, paymentId, type, amountMinor, status, createdAt }
```

### refunds
```
{ id, paymentId, orderId?, amountMinor, reason, status, processedBy, createdAt, updatedAt }
```

### commissions
```
{ id, referenceType, referenceId, vendorId?, providerId?, rate, amountMinor, status, createdAt }
```

### coupons
```
{ id, code, type, value, minOrderMinor, scope, universityId?, expiresAt, usageLimit, usedCount, status, createdAt }
```

### promotions
```
{ id, title, description, bannerUrl, scope, universityId?, startsAt, endsAt, status, createdAt }
```

## Notifications & Support

### notifications
```
{ id, userId?, universityId?, role?, title, body, type, data{}, read, createdAt }
```

### announcements
```
{ id, universityId?, scope, title, body, mediaUrl?, pinned, publishedAt, expiresAt, createdBy, createdAt }
```

### support_tickets
```
{ id, userId, universityId?, category, subject, description, priority, status, assignedTo, messages[], createdAt, updatedAt }
```

### reviews
```
{ id, targetType, targetId, userId, rating, comment, status, createdAt }
```

## Analytics & Audit

### analytics_daily
```
{ id: "{date}_{universityId}", date, universityId?, metrics{}, createdAt, updatedAt }
```

### audit_logs
```
{ id, actorId, actorRole, action, targetType, targetId, metadata{}, ip?, createdAt }
```

### system_settings
```
{ id, key, value, updatedBy, updatedAt }
```

### coming_soon_waitlists
```
{ id, serviceKey, userId, email, universityId?, createdAt }
```

## Indexes

Composite indexes (see firebase/firestore.indexes.json) for common queries:
- food_orders: (universityId, status, createdAt desc)
- food_orders: (studentId, createdAt desc)
- transport_bookings: (studentId, createdAt desc)
- community_posts: (scope, universityId, createdAt desc) / (scope, createdAt desc)
- uniqsnaps: (recipientId, status, createdAt desc)
- notifications: (userId, read, createdAt desc)
- job_listings: (universityId, status, createdAt desc)
- accommodation_listings: (universityId, status, priceMinor asc)

The unified admin/provider order APIs query each order collection with
equality-only filters (`universityId`, optional `status`/`categoryId`) and sort
the combined result in memory. They therefore need **no new composite index**;
Firestore can serve those AND-equality filters from single-field indexes.
Do not add orderBy to those Worker queries without first deploying composite
indexes of the form `(universityId, status, createdAt desc)` (and
`(universityId, categoryId, createdAt desc)` when sorting server-side) for
`transport_bookings`, `accommodation_requests`, `medical_appointments`, and
`job_applications`; `food_orders` already has the first form above. Provider
ownership checks are also applied in memory, so no provider/tenant compound
index is required.

## v2 Platform Collections (source of truth)

### food_categories
```
{ id, key: "breakfast"|"lunch"|"evening_snacks"|"dinner"|"others",
  name, order, status: "active"|"inactive", createdAt, updatedAt }
```
Exactly five seeded categories; there is deliberately no `All` category. Public read, admin/Worker write.

### service_listings
```
{ id, serviceKey, providerId, vendorId, universityId, categoryId,
  title, description, imageUrl, originalPriceMinor, offerPriceMinor?, priceMinor,
  currency, available,
  ingredients[], allergens[], variations[], addons[], stock?, prepTimeMinutes?, mealSchedule?,
  approvalStatus: "pending"|"approved"|"rejected"|"disabled"|"removed",
  status, createdBy, updatedBy, createdAt, updatedAt }
```
`priceMinor = offerPriceMinor ?? originalPriceMinor` is server-derived; the
client never supplies `universityId` on provider creation.
Unified listing collection for every service category. Student visibility gate:
`approvalStatus == approved`, `available == true`, university match. Public read
only in that state; all writes go through the Worker. Provider edits reset
moderation to `pending`; delete is soft (`removed`).

### banners / announcements
```
banners:       { id, title, subtitle, imageUrl, actionRoute,
                 universityIds[], status: "active"|"inactive", order, createdAt, updatedAt }
announcements: { id, title, body, universityIds[], status: "draft"|"published",
                 publishedAt, expiresAt, priority, createdAt, updatedAt }
```
`universityIds = []` means global. Public read only when active/published;
Worker-only writes.

### provider_profiles
```
{ uid, email, displayName, phone, universityId,
  serviceCategoryKeys[], serviceCategoryIds[], status: "pending"|"active"|"disabled",
  approved, createdBy, createdAt, updatedAt }
```
Provider sign-in requires role `provider` in claims **and** `users/{uid}`,
matching university, and an active + approved profile. Owner/admin read,
Worker-only writes.

### Unified order summaries
The admin/provider order APIs project the following shape from the five order
collections (`food_orders`, `transport_bookings`, `accommodation_requests`,
`medical_appointments`, `job_applications`):
```
{ id, collection, serviceKey, universityId, categoryId?, vendorId?, providerId?,
  studentId?, status, totalMinor, currency, itemCount, createdAt, archivedAt? }
```
`serviceKey` is derived from the collection when not stored on the record.
Archive is soft: `archivedAt`, `archivedBy`, `hiddenForAdmin`/`hiddenForProvider`,
and `updatedAt` are written; records are never hard deleted by these endpoints.

### notification_preferences
```
{ userId, channels{}, topics[], updatedAt }
```
Owner read, Worker-only write. Broadcast notifications are materialized as
per-user `notifications` docs with `userId`, `type`, `route`, `targetId`.

### Realtime composite indexes (deployed)
- `service_listings`: (`serviceKey`, `universityId`, `approvalStatus`, `available`, `createdAt desc`)
- `service_listings`: (`universityId`, `approvalStatus`, `available`)
- `service_listings`: (`serviceKey`, `universityId`, `categoryId`, `approvalStatus`, `available`)
- `provider_profiles`: (`universityId`, `status`, `approved`)
- `banners`: (`status`, `order`); `announcements`: (`status`, `publishedAt desc`)
- `notifications`: (`userId`, `createdAt desc`)

## Security Rules Principles

- Default deny.
- Users can read/write only their own user doc (limited fields).
- Tenant isolation: records with universityId require auth user's universityId match (or global role).
- Role checks via custom claims mirror + Firestore role docs; Workers are source of truth for privileged ops.
- Private collections (verification docs, receipts) readable only by owner + authorized admins.
- UniqSnap media metadata readable only by sender/recipient; media access only via short-lived signed URLs from Workers.
- No client writes to pricing, orders status transitions, payments, commissions, audit_logs.

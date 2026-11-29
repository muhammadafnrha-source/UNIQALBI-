# UniQalbi — System Architecture

## 1. Overview

UniQalbi is a multi-university student ecosystem built as a Flutter monorepo with a Firebase + Cloudflare backend. It connects students, universities, service providers, businesses, healthcare providers, transport/accommodation providers and employers.

## 2. High-Level Topology

```
┌─────────────────────────────────────────────────────────────┐
│                    Flutter Clients                          │
│  Student App | Admin Dashboard | Provider Dashboard         │
│  (Android, iOS, Web, Desktop)                              │
└──────────────┬──────────────────────────────┬───────────────┘
               │ Firebase Auth ID token       │ HTTPS
               ▼                              ▼
┌──────────────────────┐     ┌──────────────────────────────┐
│   Firebase Platform  │     │  Cloudflare Workers (Hono)   │
│  - Auth              │     │  - Token verification        │
│  - Firestore         │◄────│  - Authorization             │
│  - FCM               │     │  - R2 signed URLs            │
│  - App Check         │     │  - Business logic            │
│  - Analytics/Crash   │     │  - Payment webhooks          │
└──────────────────────┘     │  - Scheduled cleanup         │
                             └──────────────┬───────────────┘
                                            │
                                            ▼
                             ┌──────────────────────────────┐
                             │   Cloudflare R2 (Storage)    │
                             │  public-assets / private /   │
                             │  community-media / ephemeral │
                             └──────────────────────────────┘
```

## 3. Client Layer

- Flutter (latest stable), Dart, Material 3 with custom Liquid Glass design system.
- State management: Riverpod (StateNotifier/AsyncNotifier + selectors).
- Navigation: GoRouter with role-based route guards.
- Networking: Dio with interceptors (auth token, retry, logging).
- Models: Freezed + json_serializable.
- Local cache: Drift (SQLite) for offline-first lists.
- Secure storage: flutter_secure_storage (tokens, session).
- Images: cached_network_image with thumbnails.

Apps:
- `apps/student_app` — primary student-facing app.
- `apps/admin_dashboard` — Super/Platform/University admin (Flutter Web responsive).
- `apps/provider_dashboard` — vendors, providers, employers, riders.

Shared code lives in `packages/*`.

## 4. Backend Layer

### Firebase
- **Auth**: email/password, Google, Apple; email verification; password reset. Roles are authoritative in Firestore `users/{uid}.role` and mirrored into JWT custom claims; the Worker sets/refreshs claims through `firebase-admin/auth` using the service account, and both Admin and Provider gates re-read Firestore on auth/token changes.
- **Firestore**: primary structured data store. Multi-tenant by `universityId`.
- **FCM**: push notifications.
- **App Check**: attestation for clients.
- **Analytics/Crashlytics/Performance**: telemetry.

### University catalog realtime sync
- Admin Dashboard creates/updates/deletes universities through audited Worker endpoints (`/admin/universities`), which write canonical documents to Firestore `universities/{id}` with stable `id`, `slug`, `status`, and `emailDomains`.
- Student App subscribes to `FirebaseFirestore.instance.collection('universities').snapshots()` via `universitiesStreamProvider`. Firestore pushes document changes to every open app immediately, so a university added by an admin appears without polling, restart, or offline-cache expiry.
- University selection is persisted through validated Worker `PATCH /api/me` (server checks the university exists and is active), and the selected university is resolved from live Firestore streams.

### Full Admin → Student realtime sync (v2)
Every admin-managed surface uses the same pattern: the Admin Dashboard performs
an audited mutation through a privileged Worker endpoint; the Worker validates
role/university and writes canonical Firestore documents with the service
account; every Student/Provider client listens with `snapshots()` on those
collections. There is **no polling, cache TTL, restart or manual refresh**.

| Admin action | Worker endpoint | Firestore document | Student listener |
| --- | --- | --- | --- |
| Create university | `POST /admin/universities` | `universities/{id}` | `universitiesStreamProvider` |
| Create banner | `POST /admin/banners` | `banners/{id}` | `activeBannersStreamProvider` |
| Publish announcement | `POST /admin/announcements` | `announcements/{id}` | `publishedAnnouncementsStreamProvider` |
| Manage service catalog | `POST/PATCH /admin/services` | `service_categories/{id}` | `serviceCategoriesStreamProvider` |
| Manage meal categories | `POST /admin/seed` / admin config | `food_categories/{id}` | `foodCategoriesStreamProvider` |
| Approve provider listing | `PATCH /admin/listings` | `service_listings/{id}` | `serviceListingsStreamProvider` |
| Post/comment/react/report | `/api/community/*` | `community_posts`, `community_comments`, `community_reactions` | same-university streams |
| Send notification | `/admin/notifications/send` | per-user `notifications/{id}` | `ownNotificationsStreamProvider` |

This path was verified live end-to-end: a banner created through
`/admin/banners` was immediately readable by an unauthenticated public
Firestore read, and an approved listing immediately matched the exact four-filter
Student snapshot query with its deployed composite index.

### Cloudflare Workers (Hono, TypeScript)
Responsibilities:
- Verify Firebase ID tokens (JWT via Firebase public keys).
- Authorization & RBAC enforcement.
- R2 presigned upload/download URLs.
- File validation (type, size, signature).
- Business operations: orders, bookings, payments, pricing snapshots.
- UniqSnap lifecycle & deletion.
- Webhooks (payment gateways).
- Scheduled cleanup (cron triggers).
- Rate limiting (Workers KV or in-memory per-isolate + Durable Objects if needed).

### Cloudflare R2
Object storage with separate buckets/prefixes:
- `public-assets/` — CDN-cached public media.
- `private-assets/` — signed access, verification docs, receipts.
- `community-media/` — images/videos/thumbnails.
- `ephemeral-media/uniqsnap/` — private, no-store, short-lived.

### Firebase Hosting
Hosts Flutter Web builds (student app PWA + admin/provider dashboards) on dedicated sites in `uniqalbi-dev`.

## 5. Multi-Tenancy

- Every business record carries `universityId`.
- Students are scoped to their `universityId` + `campusId`.
- Island-wide content uses `universityId = null` (global) and is explicitly marked public.
- Firestore Security Rules enforce tenant isolation.
- Workers enforce university scoping on every request.

## 6. Data Flow (example: food order)

1. Student browses menu (cached list from Firestore + Drift).
2. Adds to cart (local Riverpod state).
3. Checkout → Workers `/orders` validates prices against Firestore pricing config, computes totals in minor units (LKR cents), creates order doc transactionally, decrements stock.
4. Payment (cash/COD/bank/online gateway webhook).
5. Vendor receives FCM + dashboard realtime listener.
6. Status transitions validated by Workers.
7. Collection point QR verification on pickup.

## 7. UniqSnap Architecture

See `docs/uniqsnap_lifecycle.md` (embedded in security model). Key points: private R2 object, atomic claim via Firestore transaction, short-lived signed viewing URL, deletion on view/end/expiry, scheduled orphan cleanup, no CDN caching, no public URLs.

## 8. Security Model Summary

- Firebase Auth + App Check.
- Workers verify ID token on every privileged request.
- RBAC: roles + permissions in Firestore, enforced server-side.
- Firestore Security Rules as defense-in-depth.
- Tenant isolation enforced in rules + Workers.
- No client-trusted prices/roles/payment statuses.
- Secrets in Cloudflare secrets / Firebase config, never in client.
- Audit logs for privileged actions.

## 9. Performance Strategy

- Lazy loading, cursor pagination, Riverpod selectors.
- Thumbnail-first media, WebP, compression.
- Debounced search, selective realtime listeners.
- Drift offline cache, optimistic updates where safe.
- Composite Firestore indexes.
- Aggregated daily stats docs (`analytics_daily`).
- Reduced-effects mode for low-end devices.

## 10. Cost Optimization

- Firebase Spark-compatible; avoid Cloud Functions & Cloud Storage.
- Cloudflare R2 + Workers and Firebase Hosting (generous free tiers).
- Application-level quotas before provider limits.
- Automatic media cleanup, upload quotas, sending limits.
- Per-university & per-user usage monitoring.
- Document paid services (payment gateway, phone verification).

## 11. Deployment

- GitHub Actions: lint, test, build, deploy.
- Environments: dev / staging / prod (Firebase projects + Cloudflare environments).
- Flutter Web → Firebase Hosting.
- Workers → Cloudflare (wrangler).
- Mobile releases via CI to Play Store / App Store (manual approval).

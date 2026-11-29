# UniQalbi — Implementation Checklist (v2)

Legend: `[x]` implemented and verified (locally and, where noted, live),
`[ ]` pending external credentials/approval/hardware or genuinely unverified.

Authoritative cross-app contract: `docs/platform_contracts_v2.md`.

## Phase 1 — Core Foundation
- [x] Monorepo setup (melos), Flutter apps, packages
- [x] Firebase **dev** project (`uniqalbi-dev`): Auth, Firestore, FCM, App Check, Crashlytics, Analytics, Performance
  - [ ] Staging and production Firebase projects (not created yet)
- [x] Cloudflare Workers/Hono API, R2 helpers, KV rate limiting, scheduled cleanup
  - [x] Worker deployed (`uniqalbi-api`, version `7ffe7ae8-…`), live `/health` 200 OK
- [x] Web apps deployed on Firebase Hosting (student, admin, provider); live bundles verified current
  - [x] Unused Cloudflare Pages projects removed after switching to Firebase Hosting
- [x] Design system (Material 3 Liquid Glass) + light/dark themes
- [x] Email/password auth; Google Sign-In configured in Firebase Console
  - [ ] Android SHA-1/SHA-256 fingerprints added and `google-services.json` refreshed
  - [ ] Apple Sign-In Service ID/key (Apple Developer account required)
- [x] RBAC middleware, role/permission guards, tenant filtering; CORS allowlist (no origin reflection)
- [x] University/campus/faculty/department CRUD in admin dashboard
  - [x] Realtime university catalog: audited Worker writes → Firestore `universities` → Student `snapshots()`
- [x] Student registration + university selection persisted through validated Worker `PATCH /api/me`
- [x] Role-gated Admin Dashboard (claims + Firestore role resolved on auth/token changes) → `/overview`; non-admins blocked
- [x] Admin pages: universities, structure, users, services, food orders, pricing, moderation, notifications, UniqSnap, storage, audit, analytics, **providers, listings, banners, announcements, settings, roles**
- [x] Remote app config endpoints (`/admin/config/:key` with raw `values`, versioned)
- [x] Firestore rules + indexes deployed to `uniqalbi-dev` (45 rule checks pass; no compiler warnings)
- [x] GitHub Actions CI/CD: backend typecheck/tests, Firestore emulator rules, Flutter analyze/test, Worker + Firebase Hosting deploy
  - [ ] Validate CI end-to-end with real repository secrets

## Phase 2 — Core Student Services
- [x] Food: approved `service_listings` with meal chips from live `food_categories` (Breakfast, Lunch, Evening Snacks, Dinner, Others — no “All”), real detail/cart/checkout
  - [ ] Automated refunds (payment gateway approval required)
- [x] Pricing engine (minor units, snapshots, coupons/promotions in admin)
- [x] Transportation: routes, schedules, Worker-backed bookings
- [x] Accommodation: listings, Worker-backed requests, admin approval/rejection
- [x] Healthcare: providers, listings, Worker-backed appointments
- [x] Services screen maps every active `service_categories.key` to its contract destination; unknown keys → Coming Soon

## Phase 3 — Community & Opportunities
- [x] Jobs: listings, Worker-backed applications, CV upload flow
- [x] Community: same-university realtime posts, comments, like toggle, generic reactions, reports and moderation
- [x] Notifications: FCM HTTP v1, per-user materialized broadcasts, in-app realtime inbox, unread badge, mark read/all, deep links, preferences endpoint
  - [ ] Real-device token receipt and push delivery verification
  - [ ] Web push needs `FCM_VAPID_KEY` dart-define at runtime
- [x] Customer support tickets + FAQ surfaces
- [x] Unified moderation queues (posts, comments, reports, UniqSnap) with filters, notes, assignment, resolution

## Phase 4 — UniqSnap
- [x] Camera-first capture, gallery fallback, client-side compression, responsive stories-style viewer
- [x] Private R2 uploads via presigned Worker endpoints; one-time atomic claim; view-end on every exit path; cache eviction
- [x] University-restricted recipient search, send, daily send limit, abuse reporting
- [x] Media deletion after view; scheduled expiry cleanup; failed-deletion queue and admin retry
- [x] Admin usage/monitoring and hide/restrict/remove moderation

## Phase 5 — Coming Soon (intentionally not implemented)
- [x] Kalbi AI and Drone Delivery shown as Coming Soon with Worker-backed waitlist

## Phase 6 — Production Readiness
- [ ] Payment gateway integration (awaiting approval)
- [x] Core security controls (validated DTOs, RBAC, tenant isolation, rate limits, immutable audit writes)
- [x] Firestore rules tests: **45 checks pass** (privacy, tenant isolation, privilege escalation, UniqSnap, server-only collections)
- [ ] Browser-driven authenticated Admin/Provider end-to-end workflow tests (no browser automation installed)
- [ ] Performance profiling on real Android/iOS devices
- [x] Migration from Supabase: not applicable — Firebase/R2 only
- [x] Analytics & reports (`fl_chart`, admin analytics summary, CSV/PDF export)
- [x] Documentation + setup guides
- [x] Web builds and Student release APK verified (`flutter build web --release`, `flutter build apk --release`, 64.1 MB)
  - [ ] Production Android signing key (release currently uses `signingConfigs.debug`)
  - [ ] iOS build/test (Apple account + APNs key required)
  - [ ] Store publishing

## Cross-Cutting
- [x] i18n (English, Tamil, Sinhala ARB files)
- [x] Responsive layouts (mobile/tablet/desktop) with adaptive navigation
  - [ ] Full screen-reader/keyboard/reduced-motion audit
- [x] Offline caching: Drift/SQLite on native, memory store on web, stale fallback, queued write replay
- [x] Loading/success/error/empty states across apps
- [x] Tests: shared models **3**, student **48**, admin **28**, provider **27**, backend vitest **55** in 11 files, Firestore rules **45** checks; `tsc --noEmit` clean; every `flutter analyze` clean
- [x] Immutable audit logs written by Worker for admin/provider mutations and notification sends
- [x] Storage monitoring, deletion-job retries and quota visibility

## Verified Test Matrix (final pass, current working tree)
- `npx tsc --noEmit` — 0 errors; `npx vitest run` — **11 files / 55 tests passed**
- Firestore emulator rules — **45 checks passed**, rules compiled with no warnings
- `flutter analyze` — no issues in shared_models, student_app, admin_dashboard, provider_dashboard
- `flutter test` — shared_models 3/3, student 48/48, admin 28/28, provider 27/27
- `flutter build web --release` — all three apps succeed; `flutter build apk --release` — 64.1 MB
- Live Worker `/health`, `/universities`, `/services` — 200
- `node scripts/verify_live.mjs` — all 9 checks pass (live bundles contain the new code)
- `node scripts/smoke_admin.mjs` — 10 audited admin endpoints return 200 with a super-admin token
- `node scripts/verify_realtime.mjs` — 7/7 checks pass:
  - `POST /admin/banners` created a banner immediately readable by unauthenticated public Firestore read (Student banners stream)
  - `POST /admin/listings` + approve immediately matched the exact Student listings snapshot query (`serviceKey`, `universityId`, `approvalStatus`, `available`) — composite index and rules verified live
  - test documents removed afterwards
- Live catalogs seeded idempotently: 9 service categories, the 5 exact food categories, welcome announcement
- JDK 17 installed → emulator/CI use `firebase-tools@13.35.1`

## Remaining External Blockers
1. Real devices for FCM token/push, camera and performance verification.
2. Custom domains/TLS for production web and API endpoints (dev uses Firebase Hosting + `workers.dev`).
3. Firebase staging/production projects and production service accounts.
4. Android signing keystore and Google Sign-In fingerprints; Apple Developer assets/APNs for iOS.
5. Payment gateway approval/credentials.
6. CI repository secrets: `CF_API_TOKEN`, `CF_ACCOUNT_ID`, `FIREBASE_TOKEN` (and optional vars `API_BASE_URL`, `FIREBASE_PROJECT_ID`, `WRANGLER_ENV`).
7. Browser-driven authenticated UI workflows (no automation installed); web push VAPID key dart-define.

## Definition of Done
- Feature works end-to-end against the real backend.
- Loading/success/error/empty states.
- Responsive + dark/light.
- Tests for critical workflows.
- Documented config & secrets.
- No client-trusted prices/roles/statuses.

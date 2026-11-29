# UniQalbi — Implementation Checklist

Legend: `[x]` implemented and verified locally, `[ ]` pending external
credentials/approval/hardware or not yet validated.

## Phase 1 — Core Foundation
- [x] Monorepo setup (melos), Flutter apps, packages
- [x] Firebase **dev** project (`uniqalbi-dev`): Auth, Firestore, FCM, App Check, Crashlytics, Analytics, Performance
  - [ ] Staging and production Firebase projects (not created yet)
- [x] Cloudflare Workers/Hono API, R2 helpers, KV rate limiting, scheduled cleanup
  - [x] Worker deployed with R2 buckets, KV namespace ID, Worker secrets and live `/health` 200 OK
- [x] Web apps deployed on Firebase Hosting (student, admin, provider); live URLs verified
  - [x] Unused Cloudflare Pages projects removed after switching web hosting to Firebase Hosting
- [x] Design system (Material 3 Liquid Glass) + light/dark themes
- [x] Email/password auth; Google Sign-In configured in Firebase Console
  - [ ] Android SHA-1/SHA-256 fingerprints added and `google-services.json` refreshed
  - [ ] Apple Sign-In Service ID/key (Apple Developer account required)
- [x] RBAC middleware, role/permission guards, tenant filtering
- [x] University/campus/faculty/department CRUD in admin dashboard
  - [x] Realtime university catalog: Admin Worker writes to Firestore; Student App uses `snapshots()` so new universities appear immediately
- [x] Student registration + university selection persisted through validated Worker `/api/me` update
- [x] Role-gated Admin Dashboard (custom claims + Firestore role resolved on auth/token changes) with responsive shell and sign-out
- [x] Admin Dashboard pages completed against audited Worker APIs: universities, structure, users, services, food orders, pricing/coupons, moderation, notifications/history, UniqSnap, storage, audit logs, analytics/export
- [x] Remote app config endpoints (branding, login, dashboard layout)
- [x] Firestore rules + indexes (deployed to `uniqalbi-dev`; role-escalation and type bugs fixed)
- [x] GitHub Actions CI/CD workflows present
  - [ ] Validate workflows end-to-end against real secrets

## Phase 2 — Core Student Services
- [x] Food: vendors, menus, items, cart, orders, collection points, order cancellation
  - [ ] Automated refunds (payment gateway approval required)
- [x] Pricing engine (minor units, snapshots, coupons/promotions in admin)
- [x] Transportation: routes, schedules, bookings
- [x] Accommodation: listings, requests, admin approval/rejection
- [x] Healthcare: providers, listings, appointments

## Phase 3 — Community & Opportunities
- [x] Jobs/employers: listings, applications, CV upload flow
- [x] Community: posts, comments, likes, follows, blocks, reports, moderation
- [x] Notifications: FCM HTTP v1, in-app list, admin composer
  - [ ] Real-device token receipt and push delivery verification
- [x] Customer support tickets + FAQ surfaces
- [x] Content moderation dashboard (remove posts, suspend users, review reports)

## Phase 4 — UniqSnap
- [x] Camera-first capture, gallery fallback, client-side compression
- [x] Private R2 uploads via presigned Worker endpoints
- [x] Recipient search/recents, send, daily send limit
- [x] One-time view with atomic Firestore claim and timed session
- [x] Media deletion after view; scheduled expiry cleanup
- [x] Failed-deletion queue, admin retry, storage monitoring
- [x] Privacy controls, rate limits, abuse reporting
- [x] Admin UniqSnap usage/monitoring page

## Phase 5 — Coming Soon (intentionally not implemented)
- [x] Kalbi AI shown as Coming Soon with waitlist
- [x] Drone Delivery shown as Coming Soon with waitlist

## Phase 6 — Production Readiness
- [ ] Payment gateway integration (awaiting approval)
- [x] Core security controls (validated DTOs, RBAC, tenant isolation, rate limits, immutable audit writes)
- [x] Firestore rules tests (23 checks: privacy, cross-tenant isolation, privilege escalation, UniqSnap, server-only collections)
  - [ ] Admin/provider end-to-end workflow tests
- [ ] Performance profiling on real Android/iOS devices
- [x] Migration from Supabase: not applicable — Firebase/R2 only
- [x] Analytics & reports (`fl_chart`, admin analytics summary, CSV/PDF export)
- [x] Documentation + setup guides
- [x] Web and Android builds verified (`flutter build web --release`, `flutter build apk --release`)
  - [ ] Production Android signing key (release currently uses `signingConfigs.debug`)
  - [ ] iOS build/test (Apple account + APNs key required)
  - [ ] Store publishing

## Cross-Cutting
- [x] i18n (English, Tamil, Sinhala ARB files)
- [x] Responsive layouts (mobile/tablet/desktop) with adaptive navigation tests
  - [ ] Full screen-reader/keyboard/reduced-motion audit
- [x] Offline caching: Drift/SQLite on native, memory store on web, stale fallback, queued write replay
- [x] Loading/success/error/empty states across apps
- [x] Tests: student 25, admin 5, provider 2, backend 11, Firestore rules 23 checks; TypeScript check clean
  - [ ] Admin/provider end-to-end workflow tests
- [x] Immutable audit logs written by backend for admin mutations and notification sends
- [x] Storage monitoring, deletion-job retries and quota visibility

## Verification Snapshot
- `flutter analyze`: no issues in student, admin, or provider apps
- `flutter test`: student 25/25, admin 5/5, provider 2/2
- `flutter build web --release`: student, admin, provider all succeed and deployed to Firebase Hosting
- `flutter build apk --release`: succeeds (61.1 MB)
- `npx tsc --noEmit`: 0 errors
- `npx vitest run`: 11/11 passing
- Firestore emulator rules tests: 23/23 checks passing; hardened rules redeployed to `uniqalbi-dev`
- Live Worker `/health`: `https://uniqalbi-api.uniqalbi.workers.dev/health` → 200 OK
- Live web apps: student/admin/provider Firebase Hosting URLs → 200 OK; deployed bundles contain the latest realtime-university and Admin CRUD code
- Live realtime verification: `POST /admin/universities` created a university that immediately appeared in public `GET /universities`; `DELETE /admin/universities/:id` removed it immediately
- Public Firestore REST read of `universities` with the Web API key returns 200, confirming the Student App snapshot stream can read the catalog without elevated privileges
- Live Admin endpoint smoke check: analytics summary, pricing, food orders, UniqSnap usage, audit logs and notification history all returned 200
- Student web startup no longer blocks on the FCM permission prompt; normal-browser check reaches `/#/login`, paints a Flutter canvas, and reports no console errors
- Flutter builds embed the live Worker URL via `--dart-define=API_BASE_URL=https://uniqalbi-api.uniqalbi.workers.dev`
- Note: JDK 17 is installed, so emulator tests use `firebase-tools@13.35.1` (newer CLI requires JDK 21)

## Remaining External Blockers
1. Custom domains/TLS for production web and API endpoints (dev uses Firebase Hosting and `workers.dev` URLs).
2. Firebase staging/production projects and production service accounts.
3. Android signing keystore and Google Sign-In fingerprints; Apple Developer assets for iOS.
4. Payment gateway approval/credentials.
5. Real devices for FCM, camera, and performance verification.
6. Git repository initialization and CI secret configuration (workspace is not a git repo).

## Definition of Done
- Feature works end-to-end against the real backend.
- Loading/success/error/empty states.
- Responsive + dark/light.
- Tests for critical workflows.
- Documented config & secrets.
- No client-trusted prices/roles/statuses.

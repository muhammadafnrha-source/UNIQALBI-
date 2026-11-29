# UniQalbi — Security Model

## 1. Authentication

- Firebase Authentication is the single identity provider.
- Supported methods: email/password (with email verification), Google Sign-In, Apple Sign-In (iOS/web), password reset, account recovery.
- Firebase ID tokens (JWT) are the session credential. Tokens expire ~1 hour; SDK auto-refreshes.
- Flutter stores refresh token via Firebase SDK (secure platform storage). App never stores raw passwords.
- Optional phone verification subject to provider cost (documented).
- Student identity verification: university email domain check + student ID document submission + admin approval.

## 2. Authorization (RBAC)

Roles: Super Admin, Platform Admin, University Admin, Operations Manager, Finance Manager, Food Vendor, Transportation Provider, Driver, Accommodation Provider, Healthcare Provider, Employer, Delivery Rider, Collection Point Manager, Content Moderator, Customer Support Agent, Student.

- Roles are stored on `users/{uid}.role` and mirrored into Firebase custom claims; granular permissions live in `roles`/`permissions`. Exact role strings are in `docs/platform_contracts_v2.md`.
- Provider accounts are created only by an Admin through `POST /admin/providers` with a temporary password. Sign-in requires role `provider` in claims **and** Firestore, matching university, and `provider_profiles/{uid}.status='active'` + `approved=true`. Assigned `serviceCategoryKeys` constrain every listing write.
- Super Admin alone may assign privileged roles; all role changes go through `PATCH /admin/roles` and update claims.
- Privileged roles cannot be self-assigned; Firestore rules block client writes to role/status/approval fields.
- Enforcement is **server-side** (Workers + Security Rules). Frontend hiding buttons is UX only.

## 3. Multi-Tenant Isolation

- Every business record carries `universityId`.
- Students scoped to their university; cross-university reads blocked by rules + Workers.
- Island-wide content explicitly marked `scope: "global"` and `universityId: null`.
- Tests: cross-university data access attempts must fail.

## 4. Client Trust Boundaries

Never trust client for:
- Prices, totals, commissions, fees, discounts.
- Roles, permissions, university assignment.
- Payment status (online payments verified via webhook + idempotent transaction).
- Order/booking status transitions (validated server-side).
- File metadata (type/size validated server-side via signature).

## 5. API Security (Cloudflare Workers)

- Every privileged request: verify Firebase ID token (JWT signature via Firebase public keys, expiry, audience).
- App Check token verification where supported.
- Rate limiting per IP + per user (Workers KV counters with TTL).
- Input validation (Zod schemas) on all routes.
- CORS restricted to known origins.
- Idempotency keys for payments/orders.
- Audit log writes for privileged actions.

## 6. Firestore Security Rules

- Default deny all.
- Users: read/write own doc, limited fields; no role/verification self-elevation.
- Tenant-scoped collections: require auth + universityId match or global role.
- Admin collections: require role claim verification (mirror) — but Workers is source of truth; rules block direct client writes to privileged collections.
- No client writes to: pricing, orders status, payments, commissions, audit_logs, system_settings.
- UniqSnap: metadata readable only by sender/recipient; media never directly accessible.

## 7. File & Media Security (R2)

- Separate buckets/prefixes: public-assets (CDN), private-assets (signed), community-media, ephemeral-media.
- Uploads only via Workers-issued presigned URLs after auth + validation.
- File type validation by magic bytes (signature), size limits, allowed MIME.
- Private docs (verification, receipts) via short-lived signed URLs.
- UniqSnap media: private, `Cache-Control: no-store`, no public URL, short-lived viewing session URL, deleted after view/expiry.
- No Base64 in Firestore.

## 7a. v2 Hardening (verified in `uniqalbi-dev`)
- CORS is an allowlist of the project site, each `FIREBASE_HOSTING_SITES` site ID, localhost and optional `ALLOWED_ORIGINS`; arbitrary origins are never reflected with credentials. Firestore-backed apps call the Worker from `*.web.app`, so the site IDs must be configured explicitly.
- All admin/provider mutations are audited and written by the Worker service account; clients cannot write `service_listings`, banners, announcements, provider profiles, roles, config or audit logs.
- Student reads are constrained by Firestore rules: approved+available listings, active banners, published announcements, same-university community content, owner-only notifications/UniqSnap/profiles.
- Upload keys are strictly validated server-side against the authenticated uid/university (`banners/{uid}/…`, `products/{uid}/…`, `profiles/{uid}/…`, `community/{universityId}/{uid}/…`, `uniqsnap/{uid}/…`); MIME/size checks apply and presigned PUTs are sent without Firebase auth headers.
- Public URLs are deterministic (`PUBLIC_ASSETS_BASE_URL` when configured, otherwise the Worker `/media` route); private and ephemeral buckets never get public URLs.
- UniqSnap recipient search and send validate that both users share a university.
- Role escalation, cross-tenant reads/writes, self-approval and privileged-field edits are covered by the emulator rule suite, including the exact filtered queries used by live streams.

## 8. UniqSnap Privacy & Deletion

Lifecycle (atomic, idempotent, retryable):
1. Capture + compress client-side.
2. Request upload auth (Workers verifies token).
3. Upload to private R2 `ephemeral-media/uniqsnap/{uid}/{uuid}.{ext}` (the Worker validates this exact prefix).
4. Create Firestore `uniqsnap` doc (status: uploading→sent).
5. Notify recipient (FCM, no media URL).
6. Recipient requests open → Workers atomically claims (transaction: status sent/delivered → viewing, create snap_view_session).
7. Issue short-lived viewing URL (seconds–minutes, configurable).
8. On session end (callback or timeout) → revoke access, delete R2 object + thumbnail + variants, remove references, mark deleted.
9. Deletion must succeed even if client closes/loses network → scheduled Worker retries deletion_jobs; R2 lifecycle rules as backstop.

Guarantees:
- One-time view enforced server-side (atomic claim prevents duplicate sessions).
- No forwarding, no public links, no gallery auto-save.
- Screenshot/screen-recording restrictions where platform supports (best-effort; not absolute).
- No media URLs in notifications/logs/analytics.
- Retain only minimal non-content metadata for abuse prevention.
- Admins have no unrestricted access to private snap media; abuse evidence via separate disclosed reporting process.

Expiration: unopened snaps auto-deleted after 24h (configurable). Deletion retry with exponential backoff + dead-letter + admin alert.

## 9. Payment Security

- Never store raw card details.
- Online payments verified server-side via provider webhook + signature verification.
- Idempotent transaction processing (idempotency key).
- Payment status only updated by verified webhook or admin.
- Pricing snapshot stored per order; future price changes don't alter history.

## 10. Secrets Management

- Cloudflare secrets (`wrangler secret`) for R2 keys, Firebase service account (if used), payment gateway keys.
- Firebase config via environment-specific projects.
- No secrets in repo; `.env` files gitignored; CI uses GitHub Secrets.
- Rotate on suspected compromise.

## 11. Audit & Compliance

- Audit logs for all privileged actions (actor, action, target, metadata, timestamp).
- Sensitive data (tokens, passwords, private URLs, docs) never logged.
- Abuse reporting + blocking + rate limits.
- Compliance with Sri Lankan privacy/consumer protection regulations.
- MFA for privileged admins where available.
- Account deletion workflows (right to erasure) with cascade cleanup.

## 12. App Check

- Enable App Check on supported platforms (Android Play Integrity, iOS App Attest, Web reCAPTCHA v3) to reduce abuse.
- Enforce in production; monitor in staging.

## 13. Reduced Trust for Low-Risk Paths

- Public content (university list, public announcements) readable without auth where appropriate.
- Still rate-limited and cached.

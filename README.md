# UniQalbi

A New Generation of Student Solutions — Built by Students. For Students. For a Better Tomorrow.

## Stack

- Frontend: Flutter (Android, iOS, Web, Desktop) — Material 3 Liquid Glass
- Backend: Firebase (Auth, Firestore, FCM, App Check, Analytics, Crashlytics) + Cloudflare Workers (Hono/TS) + Cloudflare R2 + Firebase Hosting

## Structure

See `docs/project_folder_structure.md`.

## Setup

### Backend (Cloudflare Workers)
```bash
cd backend/cloudflare_workers
npm install
# set secrets
npx wrangler secret put FIREBASE_SERVICE_ACCOUNT
npx wrangler secret put R2_ACCOUNT_ID
npx wrangler secret put R2_ACCESS_KEY_ID
npx wrangler secret put R2_SECRET_ACCESS_KEY
npm run dev
# Deploy
npx wrangler deploy
```

Live Worker: `https://uniqalbi-api.uniqalbi.workers.dev`

### Firebase
```bash
firebase deploy --only firestore:rules,firestore:indexes

# Rules tests (JDK 17: use firebase-tools 13; JDK 21+ can use npx firebase)
npm --prefix firebase/tests install
npx --yes firebase-tools@13.35.1 emulators:exec \
  --only firestore --project uniqalbi-dev --config firebase/firebase.json \
  "npm --prefix firebase/tests test"
```

### Firebase Hosting (web apps)
Build each Flutter web app with the deployed Worker URL, copy `build/web` into
`firebase/hosting/<student|admin|provider>`, then deploy the target:

```bash
flutter build web --release \
  --dart-define=API_BASE_URL=https://uniqalbi-api.uniqalbi.workers.dev \
  --dart-define=APP_ENV=production

# PowerShell — use the single command for full release verification
./scripts/deploy_all.ps1 -ApiBaseUrl https://uniqalbi-api.uniqalbi.workers.dev -FirebaseProject uniqalbi-dev
```

`scripts/deploy_all.ps1` rebuilds all three web apps, the Student APK, copies
each `build/web` into the matching Firebase Hosting target, deploys Worker,
rules/indexes and hosting, and supports `-Skip*` switches for partial runs.
`scripts/verify_live.mjs` checks the live API, web apps and bundled code.

Live web apps:
- Student: `https://uniqalbi-student-dev.web.app`
- Admin: `https://uniqalbi-admin-dev.web.app`
- Provider: `https://uniqalbi-provider-dev.web.app`

### Flutter
```bash
dart pub global activate melos
melos bootstrap
cd apps/student_app && flutter run

# Use the deployed API instead of the local Worker
flutter run --dart-define=API_BASE_URL=https://uniqalbi-api.uniqalbi.workers.dev --dart-define=APP_ENV=dev
```

## Environments

- **Dev Firebase project:** `uniqalbi-dev` (project number 942711889257)
- **Dev Firestore:** default database, rules + indexes deployed
- **Dev Auth:** email/password enabled; Google/Apple require console OAuth setup
- **Dev Android app:** `com.uniqalbi.student` (appId 1:942711889257:android:a7c5dd954c1ba7f70131f8)
- **Dev iOS app:** `com.uniqalbi.student` (appId 1:942711889257:ios:dbac9d919b7e8c350131f8)
- **Dev Web app:** appId 1:942711889257:web:04a487c0d482053c0131f8

Staging/prod via separate Firebase projects + Cloudflare environments (to be provisioned).

### CI secrets/variables

GitHub Actions expects these repository secrets/variables:
- Secrets: `CF_API_TOKEN`, `CF_ACCOUNT_ID`, `FIREBASE_TOKEN`
- Variables: `API_BASE_URL`, `FIREBASE_PROJECT_ID`, optional `WRANGLER_ENV`
  (leave empty to deploy the default Worker environment).

The CI workflow runs backend typecheck/tests, Firestore emulator rule tests,
all Flutter analyze/test jobs, then deploys the Worker and the three Firebase
Hosting targets on `main`.

## Documentation

- `docs/system_architecture.md`
- `docs/development_roadmap.md`
- `docs/database_schema.md`
- `docs/security_model.md`
- `docs/api_specification.md`
- `docs/project_folder_structure.md`
- `docs/ui_design_system.md`
- `docs/implementation_checklist.md`
- `docs/platform_contracts_v2.md` — authoritative cross-app Firestore/API contract

## Notes

- Kalbi AI and Drone Delivery are Coming Soon only.
- UniqSnap media is deleted after view/expiry from R2.
- University catalog is realtime: Admin Dashboard writes go through audited Worker endpoints to Firestore (`universities`), and the Student App listens with Firestore `snapshots()`, so newly added universities appear immediately without restart or cache TTL. Verified live: an admin-created university appeared in the public student catalog immediately and disappeared after deletion.
- Admin Dashboard is fully wired to audited Worker CRUD APIs with role-aware navigation, loading/error/empty states, confirmations, exports, and notification history.
- No Firebase Cloud Storage/Functions; all media via R2, custom logic via Workers.
- Payment gateway integration requires merchant approval (documented).

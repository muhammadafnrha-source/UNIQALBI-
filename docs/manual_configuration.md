# UniQalbi — Manual Configuration Guide

## 1. Google Sign-In (Firebase)

Google Sign-In cannot be enabled purely via CLI. Complete these steps in the browser:

### Step 1 — Configure OAuth consent screen
1. Open Google Cloud Console: https://console.cloud.google.com/apis/credentials/consent?project=uniqalbi-dev
2. Select **External** user type → Create.
3. Fill App name: `UniQalbi`, User support email: your email, Developer contact email.
4. Save and continue (scopes default), then save.

### Step 2 — Enable Google provider in Firebase
1. Open Firebase Console: https://console.firebase.google.com/project/uniqalbi-dev/authentication/providers
2. Click **Google** → **Enable**.
3. Set Project support email → Save.
4. Firebase will auto-create an OAuth 2.0 Web client ID in Google Cloud.

### Step 3 — (Optional) Apple Sign-In
1. Firebase Console → Authentication → Sign-in method → Apple → Enable.
2. Requires Apple Developer account + Service ID + private key (.p8).
3. Configure in Apple Developer portal, then paste credentials into Firebase.

### Step 4 — Add SHA-1/SHA-256 for Android (required for Google Sign-In on Android)
1. Generate debug keystore fingerprint:
   ```
   keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android
   ```
2. Copy SHA-1 and SHA-256.
3. Firebase Console → Project Settings → Your apps → Android app → Add fingerprint.
4. Re-download `google-services.json` and replace `apps/student_app/android/app/google-services.json`.

### Step 5 — Update Flutter code (already wired)
- `google_sign_in` package is in pubspec.
- `AuthService.signInGoogle()` is implemented in `packages/authentication/lib/src/auth_service.dart`.
- Login screen calls it via `ref.read(authServiceProvider).signInGoogle()`.

---

## 2. Firebase Cloud Messaging (Android Push)

### Already configured (code-level)
- `firebase_messaging` in pubspec
- `NotificationService` in `apps/student_app/lib/services/notification_service.dart`
- Background handler registered in `main.dart`
- `POST_NOTIFICATIONS` permission + default notification channel in `AndroidManifest.xml`
- `google-services.json` in place
- Backend FCM v1 service in `backend/cloudflare_workers/src/services/fcm.ts`
- Backend `/notifications/send` endpoint sends via FCM

### Manual steps required
1. **Android 13+ permission prompt**: The app requests `POST_NOTIFICATIONS` at runtime via `requestPermission()` in `NotificationService.init()`. No console action needed.

2. **Test on a real device or emulator with Google Play Services:**
   ```
   cd apps/student_app
   flutter run  # on a connected Android device/emulator
   ```
   - Accept the notification permission prompt.
   - Check logcat for the FCM token: `adb logcat | grep "FCM"` or check Firestore `users/{uid}.fcmTokens`.

3. **Send a test push via Firebase Console:**
   - Firebase Console → Cloud Messaging → Send your first message.
   - Enter title/body → Next → Select app `UniQalbi Student` → Send.
   - Verify the device receives it.

4. **Send a test push via backend:**
   ```
   curl -X POST http://127.0.0.1:8787/api/notifications/send \
     -H "Authorization: Bearer <ID_TOKEN>" \
     -H "Content-Type: application/json" \
     -d '{"title":"Test","body":"Hello from UniQalbi","userIds":["<UID>"]}'
   ```

5. **For production (APNs for iOS):**
   - Apple Developer → Certificates, Identifiers & Profiles → create APNs key (.p8).
   - Firebase Console → Project Settings → Cloud Messaging → iOS app → Upload APNs Authentication Key.

### FCM topic subscriptions
- Users auto-subscribe to `uni_{universityId}` topic on login (implement in `NotificationService`).
- Admin sends to a topic via backend `targetUniversityId` param.

---

## 3. Cloudflare (Backend Deployment)

1. Create Cloudflare account + API token (Workers + R2).
2. Create R2 buckets: `uniqalbi-public-assets-dev`, `uniqalbi-private-assets-dev`, `uniqalbi-community-media-dev`, `uniqalbi-ephemeral-media-dev`.
3. Create KV namespace for rate limiting, update `wrangler.toml` id.
4. Configure CORS variables in `wrangler.toml`: `FIREBASE_HOSTING_SITES` must list the Firebase Hosting **site IDs** (`uniqalbi-student-dev,uniqalbi-admin-dev,uniqalbi-provider-dev`); `ALLOWED_ORIGINS` is for custom domains only. S3 presigning uses `R2_PUBLIC_BUCKET`, `R2_PRIVATE_BUCKET`, `R2_COMMUNITY_BUCKET` and `R2_EPHEMERAL_BUCKET`, which must match the R2 bindings.
5. Apply browser CORS to each bucket before using the upload UI:
   ```
   powershell -File scripts/apply_r2_cors.ps1 -Force
   ```
   The JSON policies live in `backend/cloudflare_workers/r2-cors/`.
6. Set secrets:
   ```
   cd backend/cloudflare_workers
   npx wrangler secret put FIREBASE_SERVICE_ACCOUNT  # paste service-account-key.json content
   npx wrangler secret put R2_ACCOUNT_ID
   npx wrangler secret put R2_ACCESS_KEY_ID
   npx wrangler secret put R2_SECRET_ACCESS_KEY
   ```
7. Deploy: `npx wrangler deploy`
8. Deploy Flutter Web to Firebase Hosting:
   ```
   flutter build web --release \
     --dart-define=API_BASE_URL=https://uniqalbi-api.uniqalbi.workers.dev \
     --dart-define=APP_ENV=dev
   # copy build/web into firebase/hosting/student|admin|provider
   $env:FIREBASE_HOSTING_UPLOAD_CONCURRENCY = "1"
   npx --yes firebase-tools@13.35.1 deploy --only hosting:student --project uniqalbi-dev --non-interactive
   ```

---

## 4. Verification Checklist
- [ ] `node scripts/verify_live.mjs` — health, CORS for all three Hosting origins, catalogs and bundle checks
- [ ] `node scripts/verify_snapshot_listener.mjs` — a real Firestore `onSnapshot` listener receives an Admin write (no refresh/restart)
- [ ] `node scripts/verify_realtime.mjs` and `node scripts/smoke_admin.mjs` — audited Worker endpoints and exact Student queries
- [ ] `node scripts/verify_r2_upload.mjs` — Worker presigned PUT plus browser-like R2 CORS preflight/PUT
- [ ] Google Sign-In works on Android (after SHA-1 added)
- [ ] FCM token saved to Firestore on login
- [ ] Test push received on device
- [ ] Backend /notifications/send delivers push
- [ ] Firestore rules deployed and tested

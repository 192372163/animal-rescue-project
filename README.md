# PawSOS

Responsive Flutter frontend for **PawSOS — Every Life Matters. Every Second Counts.**

## Run locally

```powershell
.\start_all.ps1
```

This starts the backend on port `8001`, waits for `/health`, and starts the Flutter Web
release server on `http://localhost:3000` with the matching API base URL. Open that URL in a browser.
The backend's default
`ALLOWED_ORIGINS` includes this frontend origin.

To start each process separately:
```powershell
.\start_backend.ps1
# In a second PowerShell window:
.\start_frontend.ps1
```

Individual scripts are available at
[start_backend.ps1](/C:/Users/chand/OneDrive/Desktop/animal%20recuse/start_backend.ps1),
[start_frontend.ps1](/C:/Users/chand/OneDrive/Desktop/animal%20recuse/start_frontend.ps1),
and [stop_all.ps1](/C:/Users/chand/OneDrive/Desktop/animal%20recuse/stop_all.ps1).
For direct Flutter runs, use `--web-port=3000` and set
`PAWSOS_API_BASE_URL` to the backend URL so the browser origin matches backend CORS.
For Web Push, set the user-level `PAWSOS_FIREBASE_VAPID_KEY` environment variable
or pass the Firebase Web Push certificate key:
`.\start_all.ps1 -FirebaseVapidKey "YOUR_PUBLIC_VAPID_KEY"`.

## Build and validate

```powershell
dart format .
flutter analyze
flutter test
flutter build web --release --dart-define=PAWSOS_API_BASE_URL=https://your-api.example --dart-define=PAWSOS_FIREBASE_CONFIGURED=true --dart-define=PAWSOS_FIREBASE_VAPID_KEY=YOUR_PUBLIC_VAPID_KEY
flutter build apk --release --dart-define=PAWSOS_API_BASE_URL=https://your-api.example --dart-define=PAWSOS_FIREBASE_CONFIGURED=true
flutter build appbundle --release --dart-define=PAWSOS_API_BASE_URL=https://your-api.example --dart-define=PAWSOS_FIREBASE_CONFIGURED=true
```

The Android release APK and App Bundle currently use the generated debug signing key. They are development artifacts, not Play Store release-ready. The owner must configure a private release keystore and signing properties. iOS release builds require macOS and Apple signing.

## Architecture

```text
lib/
  main.dart
  app/app.dart
  core/
    api/api_client.dart
    configuration/app_configuration.dart
    models/rescue_draft.dart
    validation/form_validators.dart
  design_system/theme/app_theme.dart
  features/
    administration/
    home/
    maps/
    ngo/
    notifications/
    profile/
    rescues/
    services/
    shared/
    sos/
    veterinary/
    volunteer/
```

Feature screens and reusable presentation elements are separated; design tokens, form validation, configuration, local draft model and API client are separate core concerns. The API client uses Dio, attaches the current Firebase ID token to requests, avoids request logging and rejects non-HTTPS production URLs. Firebase Auth persists the signed-in session and refreshes ID tokens. The FastAPI backend and its route inventory are in `backend/`.

## Frontend completion matrix

| Area | Current status |
|---|---|
| Citizen home, responsive shell, themes | Implemented |
| SOS animal/condition flow, manual location, persisted local draft | Draft is stored locally; configured API submission creates a backend record, but does not itself dispatch emergency services |
| Rescue Journey and rescue history views | UI and list/history API routes exist; verify live behavior against an authorized account |
| Rescue map, address search and routes | OpenStreetMap tiles, browser/device location, geocoding search, nearby verified organizations and driving route previews |
| Profile and feature navigation | Implemented; account services require identity provider |
| NGO, volunteer, veterinary, administrator dashboards | Role navigation and backend routes exist; operational role actions require configured authentication and authorized identities |
| Login, registration, Google, recovery | Firebase email/password and Web Google flows are integrated; Android Google login also requires an Android OAuth client generated from the app signing fingerprints |
| Adoption, chat, saved locations, help | Some backend API workflows exist; identity, map, and other provider-dependent workflows still need configuration |
| Donations | Disabled; this app does not initiate or accept payments |
| Firebase push | Android token registration and backend delivery are integrated; Web push requires the Firebase Web Push VAPID key |
| Localization in Telugu, Tamil, Hindi | Not integrated |
| Medical, moderation, analytics, audit and admin actions | Not integrated |
| Test widths | Home widget test covers 320, 360, 390, 430, 768, 1024, 1440 and 1920 px |

This is not yet production-ready: configure the deployed API, Firebase Admin service account and Web Push VAPID key; provision verified organization roles; and run real account/device integration tests. No test data is presented as live rescue, adoption, hospital or NGO activity.

## Backend API matrix and required contracts

The backend is present. Implemented routes are summarized in `backend/API_INTEGRATION_MATRIX.md`; the contracts below describe work still needed to make each workflow production-ready.

| Feature | Backend contract required before integration |
|---|---|
| Authentication | Login, registration, OAuth callback, refresh/revocation, verification, recovery and authorized role claims |
| SOS | Validated report schema, idempotency, accepted response/id, upload policy, cancellation and status transitions |
| Rescue operations | Authorized assignment/accept/reject transitions, participant access, timestamps and ETA semantics |
| Location/maps | Nearby verified services, geocoding and routes are integrated; users grant location permission and organizations must have approved coordinates |
| Media | Signed upload, MIME/size limits, malware handling, progress/retry and authorized deletion |
| AI assessment | Model response/confidence contract and non-diagnostic language |
| NGO/volunteer | Organization verification, task queue, availability, dispatch, status updates and audited assignment |
| Veterinary | Authorized patient records, append/update rules, medication, vaccination and discharge contracts |
| Adoption | Authorized listings, favorites, applications, review, rejection and follow-up |
| Donations | Verified campaign, payment intent, provider webhook verification, refunds and receipt contract |
| Chat/notifications | Participant authorization, message persistence, delivery semantics, push tokens and preferences |
| Administration | Backend-enforced permissions, verification, escalation, audit trail and analytics |

## Configuration and security

The API base URL is read from the compile-time `PAWSOS_API_BASE_URL` define. The frontend startup script enables Firebase with `PAWSOS_FIREBASE_CONFIGURED=true`; direct builds must set it too. Web push additionally requires the public Web Push certificate key from Firebase Console → Project settings → Cloud Messaging:

Unauthenticated web visits open the sign-in screen. Account creation is available
for citizens, volunteers, NGOs, veterinarians, and hospitals; professional roles
remain subject to administrator verification. Administrator accounts are
provisioned server-side only. Sign-in and account creation also require a
reachable backend for Firebase profile synchronization; Firebase client
configuration alone does not enable the full application.

```powershell
flutter run -d chrome --web-port=3000 --dart-define=PAWSOS_API_BASE_URL=https://your-development-api.example --dart-define=PAWSOS_FIREBASE_CONFIGURED=true --dart-define=PAWSOS_FIREBASE_VAPID_KEY=REPLACE_WITH_PUBLIC_VAPID_KEY
```

Android and web must receive the same deployed HTTPS API origin. Set
`PAWSOS_API_BASE_URL` to the verified Render URL before a phone build:

```powershell
$env:PAWSOS_API_BASE_URL = 'https://<verified-render-service>.onrender.com'
flutter run -d <device-id> "--dart-define=PAWSOS_API_BASE_URL=$env:PAWSOS_API_BASE_URL" --dart-define=PAWSOS_FIREBASE_CONFIGURED=true
```

Do not use a placeholder hostname in a real build. The Pages workflow uses the
repository Actions variable with the same name and checks `/health` and `/ready`
before publishing.

The map uses OpenStreetMap tiles and the backend's `GEOCODING_PROVIDER_URL` and `ROUTING_PROVIDER_URL`. GPS requires the user to grant location permission; browser deployments must use HTTPS (or localhost). The Android debug build permits cleartext only for the local API URLs accepted by the client; release deployments must use HTTPS. Public OpenStreetMap, Nominatim and OSRM endpoints have fair-use policies and no service-level guarantee; use a provider suited to production traffic. Google sign-in requires the Google provider enabled and each deployed web hostname (including `localhost` during local testing) listed under Firebase Authentication → Settings → Authorized domains. Android additionally requires SHA-1 and SHA-256 fingerprints registered for the `com.pawsos.pawsos` app; then download the refreshed `google-services.json`.

Never put Firebase Admin service-account credentials or other server secrets in `--dart-define` or frontend source. Firebase client configuration and the VAPID public key are intended for client use. SOS drafts currently store only animal type and condition in local preferences; the manually entered location is deliberately not persisted. When a backend URL is configured, SOS submission creates a backend rescue record, but dispatch and emergency-provider notification are separate workflows.

## Deployment blockers

- Deployed/staging API, secure test accounts and end-to-end role authorization
- Firebase Console Google provider/domain setup, backend Admin service account, verified role provisioning, and Web Push VAPID key
- Map/GPS provider and location-consent policy
- Secure token persistence and session refresh implementation
- Media upload provider and privacy/retention policy
- Translated string catalogs and accessibility review by users
- Android signing material and store configuration
- iOS/macOS build host and Apple signing credentials

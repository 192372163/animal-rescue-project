# PawSOS Provider Setup

No live provider credentials are included in this repository. Use a secret manager or
untracked environment file for values below.

## Firebase Authentication and Cloud Messaging

- Website: https://console.firebase.google.com/
- Backend variables:
  - `FIREBASE_PROJECT_ID`
  - `FIREBASE_SERVICE_ACCOUNT_JSON`
- Obtain the project ID in Project settings.
- Create a service account and place the JSON content in the secret manager. Do not
  commit the file.
- Flutter: add Firebase configuration for each platform and initialize Firebase.
- Admin SDK is used only by the backend to verify Firebase ID tokens.
- Verification:
  - `POST /api/v1/auth/firebase/sync` with `Authorization: Bearer <firebase-id-token>`
- Success: returns the synced user ID, email, role and Firebase UID.
- Firebase FCM token registration has no live provider call until credentials are configured.

## Supabase PostgreSQL/PostGIS

- Website: https://supabase.com/dashboard
- Backend variable: `DATABASE_URL`
- Use the PostgreSQL connection URL and replace credentials in Render/Vercel secret stores.
- For migrations:
  - `cd backend`
  - `alembic upgrade head`
- Preserve SQLite for local development only.
- Enable the PostGIS extension through SQL before production geospatial columns are used.
- Verification: `GET /ready` must return `database: connected`.

## Cloudinary

- Website: https://console.cloudinary.com/
- Variables:
  - `CLOUDINARY_CLOUD_NAME`
  - `CLOUDINARY_API_KEY`
  - `CLOUDINARY_API_SECRET`
- API secrets remain backend-only. Configure signed upload endpoints before accepting media.
- Never expose verification documents or medical attachments through public delivery URLs.

## Razorpay

- Website: https://dashboard.razorpay.com/
- Variables:
  - `RAZORPAY_KEY_ID`
  - `RAZORPAY_KEY_SECRET`
  - `RAZORPAY_WEBHOOK_SECRET`
- Start in test mode.
- `POST /api/v1/payments/verify` verifies `order_id|payment_id` HMAC-SHA256.
- Live checkout is blocked until the key pair and organizational requirements are approved.
- Verify Razorpay signatures server-side; never trust a frontend success callback.

## Resend

- Website: https://resend.com/
- Variables:
  - `RESEND_API_KEY`
  - `SMTP_FROM`
- Verify and authorize a sending domain before expecting delivery.
- Provider adapter delivery status must be tracked from the actual Resend response.

## Redis

- Website: https://console.upstash.com/
- Variable: `REDIS_URL`
- Required for multi-instance WebSockets, distributed rate limits and background task coordination.
- A single-instance polling fallback remains available without Redis.

## Map, geocoding and routing

- Variables:
  - `MAP_PROVIDER_URL`
  - `GEOCODING_PROVIDER_URL`
  - `ROUTING_PROVIDER_URL`
- Use a production provider with usage, terms and attribution, for example Mapbox,
  Google Maps Platform or a licensed OSM stack.
- Configure Flutter map SDK credentials separately and never place secret credentials in Dart source.
- Verify nearby organizations through `/api/v1/organizations/nearby`.

## AI animal detection

- Variable: `AI_MODEL_PATH`
- Supply a licensed ONNX or compatible model whose species labels are documented.
- The backend must validate the model, preprocess the image, and return species,
  confidence and optional bounding boxes.
- Injury diagnosis is not claimed unless a separately trained, validated injury model exists.
- Rescue submission remains independent of AI inference.

## Frontend compile-time API configuration

```powershell
flutter run -d chrome --dart-define=PAWSOS_API_BASE_URL=https://api.example.com
```

Never put provider secrets in `--dart-define` or committed source.

## Local startup

```powershell
.\start_all.ps1
```

The script uses port `8001` and waits for `/health`.

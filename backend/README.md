# PawSOS Backend

The backend is a FastAPI/PostgreSQL-ready service. Development defaults to SQLite.

## Run locally

```powershell
cd backend
python -m venv .venv
.\\.venv\\Scripts\\Activate.ps1
pip install -r requirements.txt
copy .env.example .env
uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
```

Open `http://127.0.0.1:8000/docs`.

## Run with PostgreSQL/PostGIS

```powershell
docker compose up --build
```

Administrator API requests use verified Firebase ID tokens and the server-side
administrator role. `X-Admin-Key` is not used for application administration.

## Flutter

```powershell
flutter run -d chrome --web-port=3000 --dart-define=PAWSOS_API_BASE_URL=http://127.0.0.1:8000 --dart-define=PAWSOS_FIREBASE_CONFIGURED=true
```

The frontend origin must be listed in `ALLOWED_ORIGINS` in `.env`; the default includes
`http://localhost:3000`.

For Android emulator use `http://10.0.2.2:8000`.
Set `FIREBASE_PROJECT_ID` and `FIREBASE_SERVICE_ACCOUNT_JSON` in the backend environment.
Role-protected routes require a verified Firebase ID token and an active server-side user
profile; role headers are not accepted. Push tokens are registered to the authenticated
profile and notifications are sent through Firebase Admin when device tokens exist.

## Provision an administrator

Run this command from the `backend` directory. The target must already exist in Firebase;
email provisioning additionally requires a verified email. The service-account JSON is read
from the backend environment and is never printed.

```powershell
python -m app.scripts.provision_admin --email "admin@example.com" --operator "change-123"
```

Alternatively, provision by an existing Firebase UID:

```powershell
python -m app.scripts.provision_admin --uid "FIREBASE_UID" --operator "change-123"
```

The command updates the backend profile role and writes an audit-log entry. Public account
registration always creates Citizen profiles.

## Implemented

- Health/readiness endpoints
- Rescue creation with `Idempotency-Key`
- Rescue listing and retrieval
- Rescue status history
- Validated rescue status transitions
- Firebase ID-token verification and server-side role checks
- Authenticated notification listing/read state and push-token registration
- Firebase-token and backend-role protected administrator endpoints
- Local Firebase account provisioning command with audit logging
- SQLite development and PostgreSQL/PostGIS Docker support
- CORS and production URL validation in Flutter

## External integrations

Cloudinary, Razorpay, Resend, Redis, WebSockets, and AI inference still require provider
credentials and have no fabricated success behavior. Firebase Web Push additionally needs
the public VAPID key supplied to the Flutter Web build.

# PawSOS deployment

## Render backend

- Build: `pip install -r backend/requirements.txt`
- Start: `cd backend && uvicorn app.main:app --host 0.0.0.0 --port $PORT`
- Set `APP_ENV=production`
- Set `DATABASE_URL` to a PostgreSQL-compatible URL
- Set Firebase, CORS, and `ADMIN_API_KEY`
- Health: `/health`
- Readiness: `/ready`

Development role headers are disabled outside `APP_ENV=development`.

## Supabase PostgreSQL/PostGIS

Use Alembic migrations:

```powershell
cd backend
alembic upgrade head
```

The migration environment reads `DATABASE_URL`. Enable the PostGIS extension
before enabling production geospatial columns.

## Flutter Web

Deploy `build/web` to Vercel or Firebase Hosting. Pass:

```text
--dart-define=PAWSOS_API_BASE_URL=https://api.example.com
```

For physical Android devices use an HTTPS staging API or, for development,
the computer LAN address or an ADB reverse port:

```powershell
adb reverse tcp:8001 tcp:8001
flutter run --dart-define=PAWSOS_API_BASE_URL=http://127.0.0.1:8001
```

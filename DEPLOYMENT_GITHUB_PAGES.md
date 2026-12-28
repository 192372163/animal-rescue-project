# GitHub Pages deployment

## Frontend

The repository workflow `.github/workflows/pages.yml` builds the Flutter web app and publishes the artifact directly to the `gh-pages` branch.

Before the workflow will call the live API, configure this repository variable:

- `PAWSOS_API_BASE_URL`: public HTTPS URL of the deployed FastAPI backend, with no trailing slash.

In GitHub:

1. Open **Settings → Pages**.
2. Set **Source** to **Deploy from a branch**.
3. Select `gh-pages` and `/ (root)`.
4. Open **Settings → Secrets and variables → Actions → Variables**.
5. Add `PAWSOS_API_BASE_URL`.
6. Push to `main` or run **Deploy PawSOS web to GitHub Pages** manually.

The deployed frontend will normally be:
`https://192372163.github.io/animal-rescue-project/`

## Backend

GitHub Pages cannot run FastAPI or Firebase Admin server processes. Deploy `backend/` to Render using `render.yaml`.

The Render blueprint requires:

- a PostgreSQL database;
- `FIREBASE_PROJECT_ID`;
- `FIREBASE_SERVICE_ACCOUNT_JSON`;
- the backend public HTTPS URL;
- CORS origin `https://192372163.github.io`.

After Render supplies the backend URL, set it as `PAWSOS_API_BASE_URL` and rerun the Pages workflow. Firebase project web configuration and authorized domains must also allow the Pages origin.

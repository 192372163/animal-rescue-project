# PawSOS API Integration Matrix

| Flutter area | Backend endpoint | Status |
|---|---|---|
| Firebase profile sync | POST /api/v1/auth/firebase/sync | Firebase ID-token verified; profile role is server-controlled |
| SOS submission | POST /api/v1/rescues | Implemented and verified |
| Rescue history | GET /api/v1/rescues/{id}/history | Implemented and verified |
| NGO acceptance | POST /api/v1/rescues/{id}/accept | Implemented and role-gated |
| Volunteer assignment | POST /api/v1/rescues/{id}/assign-volunteer | Implemented and role-gated |
| Rescue status | PATCH /api/v1/rescues/{id}/status | Implemented and role-gated |
| Volunteer tasks | GET /api/v1/volunteer/rescues | Authenticated; identity is resolved from the active volunteer profile |
| Medical records | GET/POST/PATCH /api/v1/medical-records | Authenticated and veterinarian/admin role-gated; frontend creation form pending |
| Adoption listings | GET/POST /api/v1/adoptions | Implemented and verified |
| Adoption applications | POST/GET/PATCH /api/v1/adoption-applications | Applicant identity is derived from the Firebase profile; review is admin-only |
| Notifications | GET/PATCH /api/v1/notifications | Authenticated per-user reads; FCM registration and Firebase Admin delivery integrated |
| Chat | POST/GET /api/v1/conversations | Authenticated participant checks; REST polling fallback |
| Saved locations | POST/GET/DELETE /api/v1/saved-locations | Authenticated and scoped to the Firebase profile |
| Nearby organizations | GET /api/v1/organizations/nearby | Implemented with Haversine distance |
| Address search | GET /api/v1/geocoding/search | Proxies to configured geocoder and validates returned coordinates |
| Driving routes | GET /api/v1/routing/route | Proxies to configured OSRM-compatible provider and normalizes route geometry |
| Administrator analytics | GET /api/v1/admin/analytics | Implemented and role-gated |
| Provider status | GET /api/v1/integrations/status | Implemented |

Firebase authentication and Android FCM require the configured Firebase clients and Admin
service account. Android Google sign-in additionally requires the app signing fingerprints
registered in Firebase and a refreshed `google-services.json`. Web FCM additionally requires
the public VAPID key at build time. Cloudinary, Resend, Redis, licensed AI models, and production
map/geocoding/routing providers require their own configuration and applicable usage policies.

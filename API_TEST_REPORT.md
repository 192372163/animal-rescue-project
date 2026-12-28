# PawSOS API Test Report

Status values: VERIFIED, FIXED AND RETESTED, BLOCKED, NOT TESTED.

| Check | Status | Evidence |
|---|---|---|
| Backend pytest suite | VERIFIED | 38 tests passed |
| Flutter analyze | VERIFIED | No issues |
| Flutter tests | VERIFIED | 20 tests passed |
| Backend health | VERIFIED | `/health` responding on port 8001 |
| Frontend web server | VERIFIED | HTTP 200 on port 3000 |
| Firebase configuration loader | VERIFIED | Service-account JSON loads and matches configured Firebase project |
| Cloudinary configuration | VERIFIED | Live `api.ping` succeeded |
| Upstash configuration | VERIFIED | Live `/ping` returned success |
| YOLO local model | VERIFIED | Ultralytics runtime installed; configured model loaded successfully |
| Resend configuration | BLOCKED | Existing key receives HTTP 403 on `/domains` and `/emails`; key validity/permissions require dashboard correction |
| Render deployment | BLOCKED | No Render MCP tool is available in this session; dashboard account sign-in/authorization is required |
| Role-profile sync source changes | FIXED AND RETESTED | Backend compilation and targeted Flutter analysis passed |
| Authenticated live role APIs | NOT TESTED | Observable Firebase-backed browser/session credentials required |
| Cross-role rescue APIs | NOT TESTED | Isolated authorized fixtures required |
| External provider integrations | BLOCKED | Provider credentials/consent unavailable |

Provider blockers:

- Razorpay: Test credentials absent.
- Resend: live delivery credentials and send implementation require verification.
- Firebase/FCM: live browser/device identity and permissions require a shared or isolated authenticated session.
- Cloudinary/YOLO/Upstash: configuration and provider availability require credentials or local services.


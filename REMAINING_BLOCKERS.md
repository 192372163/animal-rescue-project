# PawSOS Remaining Blockers

Status values: VERIFIED, FIXED AND RETESTED, BLOCKED, NOT TESTED.

| Blocker | Status | Required action |
|---|---|---|
| Render account authorization | BLOCKED | Sign in to the intended Render account, complete SSO if applicable, and share the Render dashboard tab |
| Resend key HTTP 403 | BLOCKED | https://resend.com/api-keys — verify/replace `RESEND_API_KEY`, domain/permission scope, then use a supported verification endpoint |
| YOLO runtime | VERIFIED | Ultralytics 8.4.264 installed and configured local model loaded successfully |
| Firebase authenticated browser/device sessions | NOT TESTED | Provide an observable isolated test session or browser share |
| Verified professional role approvals | BLOCKED | Administrator approval and provider configuration |
| Razorpay Test Mode | BLOCKED | Add Test Mode credentials and approved integration configuration |
| Resend delivery | BLOCKED | Verify live credentials/domain and send implementation |
| FCM browser/device delivery | BLOCKED | Configure VAPID/device permissions and Firebase messaging |
| Cloudinary, Upstash and YOLO | BLOCKED | Provide credentials/local services and verify configuration |
| Render production database/backend | BLOCKED | Render account/provider authorization and persistent database provisioning |
| GitHub Pages production API URL | BLOCKED | Obtain verified HTTPS backend URL and configure repository variable |
| Firebase authorized domains/CORS | BLOCKED | Configure Firebase and backend with the deployed origins |
| External rescue dispatch | BLOCKED | Never send test emergencies; obtain authorized provider integrations |

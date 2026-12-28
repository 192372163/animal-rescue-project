# PawSOS API Test Report

Backend source inventory contains 69 route declarations in `backend/app/main.py`.

## Executed

| Check | Result |
|---|---|
| Backend pytest suite | 33 passed |
| Flutter analyze | No issues |
| Flutter tests | 16 passed |
| Backend health | Running on port 8001 |
| Frontend | Running on port 3000 |
| Donation campaigns with `Origin: http://127.0.0.1:3000` | HTTP 200 and CORS allow-origin returned |
| Administrator provisioning command | Succeeded for `chandrareddy7535@gmail.com` |

Provisioning evidence: Firebase email verification is now true for the account and Firebase UID `s7Y6HkMXhaRv9ib5qewGun8XixD3`.

## Current authenticated-browser phase

- Shared-page Profile still reports Guest even after the user reported an administrator sign-in.
- The live browser session is therefore not execution evidence for authenticated administrator or role APIs.
- Independent suites executed in this phase: Flutter analyze clean; 16 Flutter tests passed; 33 backend tests passed.
- Expanded execution: 18 Flutter tests passed; 37 backend tests passed, including support, notifications, adoption duplicate prevention, and rescue conversation fixtures.
- Role-selection update: Flutter analyze clean; 18 Flutter tests passed; 38 backend tests passed.
- Live browser role selector: Citizen, Volunteer, Organization / NGO, Veterinarian, Hospital and Administrator rendered; Administrator selection showed restricted login-only guidance.
- Backend citizen professional applications: isolated test passed for pending volunteer, veterinarian, organization/NGO and hospital applications.
- Browser automation context: `127.0.0.1:3000`, Firebase persistence databases exist, but `firebaseLocalStorage` has no persisted keys in the automation context.
- Frontend and backend listeners remain active on ports 3000 and 8001.

## Not claimed as executed

No claim is made here that every of the 69 routes was exercised across valid/invalid auth and roles. Browser auth-dependent and role-dependent route coverage requires an authenticated, observable browser/session or isolated test credentials.

## Provider status

- Firebase: native account verification/provisioning is operational at CLI level; browser session verification remains inconsistent because the shared browser reload presents Guest.
- Resend: `.env` `SMTP_FROM` duplicate prefix corrected. No application email send implementation was found, and live Resend delivery was not executed.
- Razorpay: credentials absent.
- FCM: physical-device/browser permission and live delivery testing are external.


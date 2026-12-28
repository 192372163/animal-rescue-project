# PawSOS Bug Fix Report

## Fixed

- Donations backend route crashed because `DonationCampaign` was not imported. Import added and public campaign route retested with HTTP 200/CORS.
- Unauthenticated Donations screen attempted authenticated donation history. Screen now loads public campaigns and only requests history for a signed-in Firebase user.
- Email verification flow now uses Firebase native `sendEmailVerification`, resend cooldown, reload, forced token refresh, backend sync, and explicit status messages.
- Backend Firebase profile sync response now includes `email_verified`.
- Resend `SMTP_FROM` configuration corrected from `SMTP_FROM=SMTP_FROM=...` to `SMTP_FROM=...`.
- Guest Support screen no longer requests authenticated ticket data or displays raw 401/Dio error text; it presents sign-in guidance and suppresses the authenticated empty state.
- Added a clear six-role login/registration selector. Administrator is login-only. Professional registration submits pending verification applications; backend role assignment remains administrator-controlled.
- Backend professional application endpoints now allow authenticated citizens to create pending volunteer, veterinarian, NGO organization, and hospital applications instead of requiring a role that cannot normally be obtained before approval.

## Verification

- Flutter analyze: no issues.
- Flutter tests: 18 passed.
- Backend tests: 38 passed.
- Live browser: all six role choices rendered and Administrator login-only guidance rendered.
- Live role-selector interaction: all six choices changed the login action text correctly. Citizen/Volunteer/Organization/NGO/Veterinarian/Hospital registration controls rendered where applicable.
- Added dedicated “Select Your Role” screen with six role cards. Profile → Sign in now opens role selection. Role cards open role-specific login; login includes Change Role and back navigation. Live browser role-card and Change Role navigation retested.
- Authenticated shells now show Sign out in mobile app bar, desktop top bar and desktop sidebar. Sign out clears Firebase session and routes to role selection. Controls are hidden for Guest. Live authenticated administrator execution remains blocked by browser-session mismatch.
- Administrator user cards now show visible Change role and Suspend/Restore actions instead of hiding them in a menu.
- Professional approval assigns the corresponding role; rejection resets NGO/hospital roles to Citizen and prevents that role from being approved. Approved accounts open the assigned role dashboard after login; the admin account does not change its identity.
- Volunteer workspace: availability now loads from the volunteer profile and toggles Available/Unavailable instead of always setting Available; Training navigation now opens a dedicated training screen rather than the task dashboard.
- Hospital role no longer falls back to the veterinarian clinical screen. Added a hospital-specific Patients, Admissions, Appointments and Records workspace; admissions use rescue status APIs and appointments explicitly report the missing backend scheduling API. Added `/api/v1/hospitals/mine` for hospital profile details.
- Login route-stack fix: successful LoginScreen authentication now pops to the root PawSOS shell instead of revealing the underlying Role Selection route. Backend role sync determines the dashboard shown.
- Role shells: NGO now has organization-aware operations/incoming/map/shelter/analytics/profile routing with rescue accept and available-volunteer assignment actions. Veterinarian and hospital use dedicated role workspaces instead of identical fallbacks. Administrator Audit uses its own audit-log screen.
- Broad application pass: Flutter/backend suites pass, backend health/public API/CORS verified, shared browser role selection and Citizen login navigation verified. Removed misleading preview-only text from shared role dashboards.

## Not independently verified

- Shared browser Firebase session persistence; reload shows Guest.
- Live Firebase verification email delivery.
- Live Resend email delivery/application send.
- Administrator browser login/dashboard.
- Browser-authenticated role workflows. Playwright context evidence: Firebase persistence database exists but `firebaseLocalStorage` has no keys, consistent with automation browser-context/profile isolation rather than a demonstrated application sign-out or auth reset.


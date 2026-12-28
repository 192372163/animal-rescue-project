# PawSOS Screen Functionality Matrix

| Role | Screen | Connected API / integration | Actual evidence | Status | Remaining blocker |
|---|---|---|---|---|---|
| Guest/citizen | Home | Rescues, Firebase notifications | Loads in running browser | PASS | Browser session/location permission |
| Guest/citizen | Rescue Map | Nominatim, OSRM, OSM tiles | Map loads; browser location can be blocked | PARTIAL/BLOCKED | Browser GPS permission |
| Citizen | SOS report | Rescue create API | Flutter tests cover flow/draft; runtime submission needs account/API check | NOT TESTED | Account/API browser evidence |
| Citizen | My Rescues | Rescue list/history APIs | Screen previously loaded | PASS | Live account-specific verification |
| Citizen | Adoption | Adoption APIs | Screen loads | NOT TESTED | Browser interaction/API data |
| Citizen | Donations | Donation campaign API | Public campaign endpoint fixed and verified; authenticated history requires sign-in | FIXED AND RETESTED | Razorpay credentials |
| Citizen | Support | Support ticket APIs | Screen loads; authenticated operations depend on session | NOT TESTED | Signed-in browser session |
| Citizen | Support (guest) | Support-ticket API guard | Guest state avoids protected request and shows sign-in guidance | FIXED AND RETESTED | Live signed-in ticket operations |
| Citizen | Profile | Firebase Auth/API profile sync | Guest state observed | NOT TESTED | Shared browser Firebase session |
| Role dashboards (shared) | RolePage/role navigation | Role data/API surfaces | Simulated role dashboard widget test passes | SIMULATED PASS | Live authenticated role session |
| Citizen | Email verification | Firebase native verification | Native flow implemented and Flutter analyzer passed | FIXED; runtime delivery pending | Authenticated browser/email action |
| All roles | Account login/registration | Firebase Auth + backend role sync | Six-role selector rendered in live browser; administrator registration restricted; live role login/logout needs authenticated session | FIXED AND RETESTED (UI) | Live account credential/session |
| Guest | Select Your Role | Profile Sign in navigation + role-specific LoginScreen | Dedicated six-card role selection; Citizen card and Change Role verified live | FIXED AND RETESTED | None |
| Admin | Dashboard | Admin analytics/activity/rescue APIs | Not verified in shared browser session | NOT TESTED | Shared browser admin session |
| Admin | User/role/rescue/support/audit screens | Admin APIs | Source exists; not browser-verified | NOT TESTED | Authenticated admin session |
| NGO | Dashboard | NGO/rescue APIs | Source exists | NOT TESTED | Verified account/browser session |
| Volunteer | Dashboard/task center | Volunteer/rescue APIs | Source exists | NOT TESTED | Verified account/browser session |
| Veterinarian | Dashboard | Medical-record APIs | Source exists | NOT TESTED | Authorized account/browser session |
| Hospital | Dashboard | Hospital/medical APIs | Source exists; hospital-specific UI inventory required | NOT TESTED | Authorized account/browser session |


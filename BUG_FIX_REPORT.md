# PawSOS Bug Fix Report

Status values: VERIFIED, FIXED AND RETESTED, BLOCKED, NOT TESTED.

| Area | Defect | Correction | Status |
|---|---|---|---|
| Role registration | Professional role could not be consistently persisted from selected registration role | Registration role is sent during Firebase profile synchronization and the backend creates the user with the requested role only for new non-administrator accounts | FIXED AND RETESTED |
| Administrator registration | Self-registration risk | Administrator registration remains restricted and backend sync rejects requested administrator role | FIXED AND RETESTED |
| Role fallback UI | Placeholder role-module implementation described an unfinished section | Removed the placeholder widget and routed fallback indices to real role workspaces/dashboard implementations | FIXED AND RETESTED |
| Provider/deployment credentials | Production provider configuration unavailable | No credentials fabricated; external configuration remains a provider-specific blocker | BLOCKED |
| Cross-role rescue execution | Live authorized workflow not observable | Backend workflow transitions are source-covered and require isolated role fixtures | NOT TESTED |
| Rescue status authorization | An assigned rescue status could be changed by an unrelated NGO, volunteer, hospital or veterinarian | Added role-specific ownership checks for rescue assignments and role-allowed status transitions | FIXED AND RETESTED |
| Appointment lifecycle | Appointment status accepted invalid terminal or backward transitions | Added explicit status transition rules and rescheduling controls for veterinarian/hospital workspaces | FIXED AND RETESTED |
| Medical record ownership | Medical records used inconsistent veterinarian identifiers and hospital listing was not ownership-scoped | Unified veterinarian profile/user identifier handling and scoped hospital records to the owning hospital | FIXED AND RETESTED |
| Profile disconnected control | Language row appeared unavailable without a working action | Removed the dead localization row; no fake language switching behavior remains | FIXED AND RETESTED |


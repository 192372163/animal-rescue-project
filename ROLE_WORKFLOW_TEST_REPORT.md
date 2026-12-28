# PawSOS Role Workflow Test Report

## Administrator

- Provisioning command succeeded; this verifies Firebase account lookup, email verification, and backend role provisioning.
- Browser administrator login/dashboard was reported by the user but could not be independently observed: the shared browser Profile page continues to show Guest.
- Administrator dashboard/workflow execution is therefore NOT TESTED in this shared session.

## Citizen

- Citizen shell and primary screens have been observed previously.
- Firebase-authenticated role workflows require an observable signed-in session.

## Role selector live browser

- Citizen: login button updated to “Log in as Citizen”.
- Volunteer: login button updated to “Log in as Volunteer”.
- Organization/NGO: login button updated to “Log in as Organization / NGO”.
- Veterinarian: login button updated to “Log in as Veterinarian”.
- Hospital: login button updated to “Log in as Hospital”.
- Administrator: login button updated to “Log in as Admin”; restricted registration guidance shown.
- Registration mode:
  - Citizen: full-name field and account creation.
  - Volunteer: professional application workflow.
  - Organization/NGO: organization name field.
  - Veterinarian: professional application workflow.
  - Hospital: hospital name field.
  - Administrator: restricted.

Live credential login/dashboard redirect/logout remains NOT TESTED because the automation browser cannot provide an observable Firebase session.

## NGO, Volunteer, Veterinarian, Hospital

- Role dashboards/routes exist in source.
- End-to-end browser/API workflow testing was not completed with authorized sessions and therefore remains NOT TESTED.

No test emergency request was sent to real emergency services or external rescue organizations.


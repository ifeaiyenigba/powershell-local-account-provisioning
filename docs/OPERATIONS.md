# Operations Notes

## Before Apply

1. Confirm the starter list and the exact target PC.
2. Confirm the PC name in config matches the PC where the script will run.
3. Confirm department local groups and any folder, printer, application or
   Remote Desktop permissions those groups should receive.
4. Confirm the app profile for each user and that winget, internet access and
   Microsoft 365 licensing are ready.
5. Run DryRun and review every account and app plan row.
6. Confirm no `Invalid` rows remain.
7. Confirm the local Administrators group is not requested unless separately
   approved.
8. Decide whether accounts should remain disabled until the start date.
9. Agree the secure temporary password handover process if enabling accounts.

## During Apply

1. Open PowerShell as local administrator on the target PC.
2. Keep the generated plan, log and journal together under the change record.
3. Do not edit the journal during the run.
4. If a row fails, review the log before retrying. Existing users and missing
   group memberships are reconciled idempotently, but the cause still needs to
   be understood.
5. Do not set `AllowAdministratorGroup` to true without explicit approval.
6. Watch winget output for app failures. A failed app does not erase the
   account journal, so review before retrying.

## After Apply

1. Verify created local users, enabled state, expiry dates and group
   memberships in Computer Management or with `Get-LocalUser` and
   `Get-LocalGroupMember`.
2. Test sign-in only through the approved handover process.
3. Assign and test folder, printer, application and Remote Desktop permissions
   for custom groups separately.
4. Sign in as the user and run `Start-OutlookSignIn.ps1 -OpenAppSignIns`.
5. Confirm Outlook mail, shared mailboxes, calendar, signature, Google Drive,
   Chrome and Teams sign-in with the account owner entering credentials and MFA.
6. Store the journal and Outlook checklist according to audit retention policy.
7. Repeat the reviewed batch on each additional PC where the person needs a
   local account. Local accounts do not roam.

## Rollback decision

Use rollback when the wrong batch was applied or the change is withdrawn.
Preview first and run Apply rollback on the same PC. Default rollback disables
created local users instead of deleting them, which preserves evidence and
allows investigation. Installed apps are kept by default because other users
may need them. Delete created users, empty created groups or installed apps
only when retention and audit requirements allow it.

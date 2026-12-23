# PowerShell Local Account Provisioning Toolkit

Version 2.1.1

A safety-first PowerShell toolkit for provisioning local Windows user accounts,
local security groups and workstation apps from CSV. It is designed for
standalone and workgroup PCs.

No Active Directory, domain controller, domain join, RSAT, OU or user principal
name is required.

The included proof uses fictional people, a fictional PC name and mock local
account state. It makes no changes to a real PC.

![Simulated Windows workstation proof](proof/windows-workstation-proof.png)

![Mock dry-run terminal proof](proof/terminal-proof.png)

![Local account provisioning workflow](proof/workflow.png)

## What it does

- Imports starter details from CSV.
- Generates local usernames in `firstInitial.lastName` format when one is not
  supplied.
- Maps departments to local role groups from JSON config.
- Creates missing approved local groups when `CreateMissingGroups` is true.
- Enforces an allowed-group list.
- Blocks the local `Administrators` group by default, even if a CSV requests it.
- Rejects password, secret, token and credential columns in CSV files.
- Rejects legacy domain columns such as `SamAccountName` and
  `UserPrincipalName`.
- Checks that the CSV target computer matches the configured PC.
- Detects duplicate usernames, invalid dates, expiry dates before start dates
  and missing required fields before any change is attempted.
- Produces a reviewable plan in CSV and JSON.
- Distinguishes `CreateLocalUser`, `AddMissingGroups`, `NoChange` and `Invalid`.
- Writes structured JSONL logs without passwords.
- In Apply mode, journals every created local group, created local user and
  added group membership.
- Provides rollback from the journal. Rollback removes only recorded group
  memberships and disables recorded created users by default.
- Downloads and installs approved apps with winget using app profiles.
- Standard profile includes Google Chrome, Google Drive for Desktop, Microsoft
  365 Apps including Outlook, Microsoft Teams, Zoom, Adobe Acrobat Reader,
  7-Zip and VLC.
- IT profile adds Notepad++ and Visual Studio Code.
- Skips apps already installed and deduplicates apps across users and profiles.
- Generates an Outlook and app sign-in checklist for first logon.
- Includes `Start-OutlookSignIn.ps1` to open Outlook, Google Drive, Chrome and
  Teams sign-in surfaces for the account owner.

## Safety model

DryRun is the default. Apply mode is explicit and must run:

- on the Windows PC where the local accounts will exist
- in PowerShell as local administrator
- with the built-in `Microsoft.PowerShell.LocalAccounts` cmdlets available
- with `winget.exe` from Microsoft App Installer available when apps will be
  installed
- with internet access for app downloads, unless your winget source is local
- after the dry-run plan has been reviewed

New accounts are disabled by default. An account is enabled only when both
`-EnableAccount` and a `SecureString` temporary password are supplied. The
temporary password is never read from CSV and never written to a log or journal.

Custom local groups do not grant access by themselves. Folder, printer,
application and Remote Desktop permissions still need to be assigned to those
groups separately.

Outlook, Google Drive, Chrome and Teams sign-in must be completed by the
account owner. The toolkit opens the apps and provides a checklist, but it never
asks for, reads or stores mailbox passwords or MFA codes.

## Project layout

```text
config/provisioning.example.json       Fictional PC, group and app mapping
samples/users.sample.csv               Fictional starter records
samples/mock-state.json                Fictional users, groups and installed apps
samples/users.invalid.csv              Validation failure fixture
samples/rollback-journal.sample.jsonl  Fictional rollback journal
src/AccountProvisioning.psm1           Planning, validation, logging and rollback logic
src/Invoke-AccountProvisioning.ps1     DryRun and Apply entry point
src/Invoke-ProvisioningRollback.ps1    Rollback entry point
src/Start-OutlookSignIn.ps1            First-logon Outlook and app sign-in helper
tests/Invoke-Tests.ps1                 Dependency-free test runner
proof/                                 Captured mock dry-run, tests and rollback proof
```

## Quick start: mock dry-run

PowerShell 7 or Windows PowerShell 5.1 can run the planning and test code.
From the project folder:

```powershell
.\src\Invoke-AccountProvisioning.ps1 `
  -CsvPath .\samples\users.sample.csv `
  -ConfigPath .\config\provisioning.example.json `
  -MockStatePath .\samples\mock-state.json `
  -OutputDirectory .\output
```

Expected result with the supplied fictional data:

- `a.okafor`: `AddMissingGroups`
- `t.bakare`: `CreateLocalUser`
- `m.bello`: `NoChange`
- `c.nwosu`: `CreateLocalUser`
- local groups to create: `IT Support`, `Printer Users`, `Customer Support`
- Chrome and 7-Zip: `SkipInstalled`
- Google Drive, Microsoft 365 Apps with Outlook, Teams, Zoom, Adobe Reader,
  VLC, Notepad++ and VS Code: `InstallApp`
- Outlook: 3 `ManualSignInRequired`, 1 `AlreadyConfigured`
- no local account or app changes

## Run the tests

```powershell
.\tests\Invoke-Tests.ps1
```

The tests cover local username generation, create and reconcile planning,
missing local group creation, Administrators blocking, duplicate detection,
wrong-computer detection, date and expiry validation, secret-column rejection,
legacy domain-column rejection, plan export, rollback ordering, generated
username collisions, app profiles, installed-app skipping, unknown app
rejection, manual Outlook sign-in planning and checklist export.

## CSV format

Required columns:

| Column | Purpose |
| --- | --- |
| `FirstName` | Given name |
| `LastName` | Surname |
| `Department` | Used for local group mapping |
| `Title` | Job title, stored in the local account description |

Optional columns:

| Column | Purpose |
| --- | --- |
| `Username` | Explicit local username. Leave blank to generate one. |
| `ComputerName` | Target standalone or workgroup PC name |
| `Location` | Location, stored in the local account description |
| `StartDate` | Start date in `yyyy-MM-dd` format |
| `ExpiryDate` | Local account expiry date in `yyyy-MM-dd` format |
| `Groups` | Extra approved local groups separated by semicolons |
| `AppProfile` | App profile from config, such as `Standard`, `IT`, `Finance` or `Support` |
| `WorkEmail` | Work email shown on the Outlook sign-in checklist |

Do not add passwords or other secrets to the CSV. The importer rejects those
columns.

## Config format

Copy `config/provisioning.example.json` and replace the fictional values:

- `TargetComputerName`: the PC this batch is allowed to run on
- `CreateMissingGroups`: create approved local groups that do not exist yet
- `AllowAdministratorGroup`: keep `false` unless local administrator access is
  explicitly approved
- `DepartmentGroupMap`: department to local group mapping
- `DefaultGroups`: local groups planned for every valid user
- `AllowedGroups`: the only local groups the toolkit may assign
- `GroupDescriptions`: descriptions for custom local groups it creates
- `InstallApps`: turn winget app installation on or off
- `DefaultAppProfile`: profile used when CSV `AppProfile` is blank
- `AppProfiles`: named app bundles, such as Standard, IT, Finance and Support
- `AppCatalog`: approved apps with display name, winget ID, scope and optional
  verification paths
- `OutlookSignIn`: manual Outlook sign-in and checklist settings

Split batches by computer. Local accounts exist only on the PC where they are
created, so the same person may need a separate local account on another PC.

## Apply mode

Review the dry-run plan first. Then open PowerShell as administrator on the
target PC:

```powershell
.\src\Invoke-AccountProvisioning.ps1 `
  -CsvPath .\users.csv `
  -ConfigPath .\provisioning.json `
  -Mode Apply `
  -OutputDirectory .\output
```

This creates approved missing local groups, creates disabled local accounts,
adds approved group memberships, downloads and installs missing approved apps
with winget, and generates the Outlook sign-in checklist.

Use `-SkipApps` to provision accounts only. Use `-SkipOutlookSignIn` to skip the
Outlook checklist. Use `-LaunchOutlookSignIn` only when the current Windows user
is one of the provisioned users.

To create enabled accounts with a temporary password, collect it as a
SecureString in the operator session:

```powershell
$temporaryPassword = Read-Host 'Temporary password' -AsSecureString

.\src\Invoke-AccountProvisioning.ps1 `
  -CsvPath .\users.csv `
  -ConfigPath .\provisioning.json `
  -Mode Apply `
  -EnableAccount `
  -TemporaryPassword $temporaryPassword `
  -OutputDirectory .\output
```

Use a proper handover process for temporary passwords. Do not send them in
plain text. Ask the user to change the password at first sign-in according to
your local policy.

## Outlook and app sign-in

After the user signs in to their local Windows account, run this as that user,
not as administrator:

```powershell
.\src\Start-OutlookSignIn.ps1 `
  -WorkEmail user@example.com `
  -OpenAppSignIns
```

It opens Outlook, Google Drive for Desktop, Chrome and Teams where available.
The user signs in personally, including MFA. The helper then checks for a
classic Outlook profile and writes a small status JSON file without credentials.

Preview the helper without opening apps:

```powershell
.\src\Start-OutlookSignIn.ps1 `
  -WorkEmail user@example.com `
  -OpenAppSignIns `
  -DryRun
```

## Rollback

Preview rollback from a journal:

```powershell
.\src\Invoke-ProvisioningRollback.ps1 `
  -JournalPath .\output\<run-id>-journal.jsonl
```

Apply rollback as local administrator on the same PC:

```powershell
.\src\Invoke-ProvisioningRollback.ps1 `
  -JournalPath .\output\<run-id>-journal.jsonl `
  -Mode Apply
```

Default rollback removes recorded local group memberships in reverse order and
disables local users recorded as created. It does not delete users, groups or
installed apps. Deleting created users requires `-RemoveCreatedUsers`.
Removing created groups requires `-RemoveCreatedGroups`, and a group is removed
only when it is empty. Uninstalling apps installed by the run requires
`-RemoveInstalledApps`; apps are kept by default because other users may need
them.

## Proof included

The `proof` folder contains:

- `dry-run.txt`: captured mock local provisioning dry-run
- `dry-run-plan.csv` and `dry-run-plan.json`: generated account plan
- `app-plan.csv` and `app-plan.json`: generated app download plan
- `outlook-sign-in-checklist.md`: generated first-logon checklist
- `outlook-sign-in-dry-run.txt`: captured Outlook helper dry-run
- `dry-run.log.jsonl`: structured dry-run log
- `tests.txt`: captured test run, 13 passed
- `rollback-dry-run.txt`: captured rollback preview
- `invalid-dry-run.txt`: validation failures for a deliberately invalid CSV
- `windows-workstation-proof.png`: realistic simulated Windows desktop with PowerShell and Outlook sign-in
- `terminal-proof.png`: visual summary generated from the captured outputs
- `workflow.png`: local provisioning workflow diagram

The proof uses fictional people and the fictional PC `WS-LAGOS-01`. It does not
claim a production deployment.

## Limitations

- Apply mode has not been run against a real Windows PC in this proof package,
  so winget downloads and Outlook profile creation still need a pilot PC test.
- Microsoft 365 Apps installation does not activate Office or sign in to
  Outlook. The user needs a valid licence and must sign in personally.
- Google Drive, Chrome and Teams sign-in also remain manual.
- The toolkit runs on one PC at a time. Use your normal software deployment or
  remote management tool to run reviewed batches on multiple PCs.
- It does not create Microsoft accounts, Microsoft 365 accounts, mailboxes or
  cloud identities.
- It does not assign folder, printer or application permissions to custom
  groups.
- It does not remove group memberships during normal provisioning. Removal is
  limited to journal-based rollback.
- Local accounts do not roam between PCs and passwords are not centrally
  managed.

## Portfolio summary

Built a safety-first PowerShell workstation provisioning toolkit for standalone
and workgroup Windows PCs, with local account creation, department local-group
mapping, missing-group creation, Administrators blocking, winget app profiles
for Chrome, Google Drive, Microsoft 365 Apps with Outlook, Teams, Zoom and
utilities, installed-app skipping, dry-run planning, structured logging,
journal-based rollback, an Outlook first-logon sign-in helper and mock-state
tests. The proof package uses fictional data and demonstrates account, app and
Outlook sign-in planning without a domain.

# Portfolio Card Copy

## PowerShell Local Account Provisioning

Safety-first PowerShell workstation provisioning toolkit for standalone and
workgroup Windows PCs. It imports starter records from CSV, creates local
accounts, maps departments to approved local groups, creates missing role
groups, checks the target computer name, and downloads approved apps with
winget using Standard, IT, Finance and Support profiles. Profiles include
Chrome, Google Drive for Desktop, Microsoft 365 Apps with Outlook, Teams, Zoom,
Adobe Acrobat Reader, 7-Zip, VLC and IT utilities. It skips installed apps,
blocks the local Administrators group by default, never takes passwords from
CSV, generates an Outlook first-logon sign-in checklist, and journals account,
group and app changes for rollback.

Proof: mock dry-run, generated plan, structured log, rollback preview, invalid
input handling and 13 passing dependency-free tests using fictional data.

Suggested tags: PowerShell, Windows, Local Accounts, Workgroup, Winget,
Chrome, Google Drive, Outlook, Automation, Dry Run, Rollback

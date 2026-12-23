# Changelog

## 2.1.1 - 2026-12-22

- Added a realistic simulated Windows workstation proof image showing the
  PowerShell dry-run, desktop app icons, taskbar and Outlook sign-in window.
- Kept the fictional proof data and simulation label visible so the image is
  not presented as a live production screenshot.
- Updated README proof images.

## 2.1.0 - 2026-12-22

- Added workstation app provisioning with winget.
- Added Standard, IT, Finance and Support app profiles.
- Added Chrome, Google Drive for Desktop, Microsoft 365 Apps including
  Outlook, Teams, Zoom, Adobe Acrobat Reader, 7-Zip, VLC, Notepad++ and Visual
  Studio Code to the approved app catalog.
- Added installed-app detection, app deduplication across profiles and app plan
  CSV and JSON export.
- Added `AppProfile` and `WorkEmail` CSV columns.
- Added Outlook sign-in planning and a generated first-logon checklist.
- Added `Start-OutlookSignIn.ps1` to open Outlook, Google Drive, Chrome and
  Teams sign-in surfaces for the account owner without collecting credentials.
- Added app install journal entries. Rollback keeps installed apps by default
  and uninstalls them only with `-RemoveInstalledApps`.
- Refreshed fictional samples, proof outputs, screenshots, README, operations
  notes and portfolio copy.
- Expanded the dependency-free test suite from 9 to 13 tests.

## 2.0.0 - 2026-12-22

- Rebuilt the toolkit for local Windows accounts on standalone and workgroup
  PCs.
- Removed the domain dependency, including OU mapping, user principal names,
  manager lookup and RSAT requirements.
- Added target computer validation so a batch cannot quietly run on the wrong
  PC.
- Added local role group mapping and optional creation of missing approved
  local groups.
- Added default blocking of the local Administrators group.
- Added local account expiry date support.
- Added rejection of legacy domain CSV columns.
- Updated Apply mode to use built-in LocalAccounts cmdlets and require local
  administrator rights on the target PC.
- Updated rollback for local users, local group memberships and created local
  groups.
- Refreshed fictional samples, proof outputs, screenshots, README, operations
  notes and portfolio copy.
- Expanded the dependency-free test suite from 7 to 9 tests.

## 1.0.0 - 2026-12-22

- Initial CSV account provisioning proof package.
- Added DryRun planning, validation, structured logging, journal-based
  rollback, fictional sample data and captured proof outputs.

<#
.SYNOPSIS
Starts the manual Outlook and app sign-in step for the signed-in user.

.DESCRIPTION
Run this as the staff member, not as administrator. It opens Outlook and,
optionally, Chrome, Google Drive and Teams sign-in surfaces. The account owner
enters their own password and MFA code. This script never asks for, reads or
stores credentials.
#>
[CmdletBinding()]
param(
    [string]$WorkEmail,
    [switch]$OpenAppSignIns,
    [switch]$DryRun,
    [string]$StatusPath = (Join-Path (Get-Location) 'outlook-sign-in-status.json')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Test-IsWindows {
    return [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT
}

function Find-OutlookExecutable {
    $candidates = @(
        (Join-Path $env:ProgramFiles 'Microsoft Office\root\Office16\OUTLOOK.EXE'),
        (Join-Path ${env:ProgramFiles(x86)} 'Microsoft Office\root\Office16\OUTLOOK.EXE')
    )
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate)) { return $candidate }
    }
    $command = Get-Command outlook.exe -ErrorAction SilentlyContinue
    if ($null -ne $command) { return $command.Source }
    return $null
}

function Find-FirstExistingPath {
    param([string[]]$Candidates)
    foreach ($candidate in $Candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate)) { return $candidate }
    }
    return $null
}

function Test-OutlookProfileConfigured {
    if (-not (Test-IsWindows)) { return $false }
    $profileRoot = 'HKCU:\Software\Microsoft\Office\16.0\Outlook\Profiles'
    if (-not (Test-Path -LiteralPath $profileRoot)) { return $false }
    return @(Get-ChildItem -LiteralPath $profileRoot -ErrorAction SilentlyContinue).Count -gt 0
}

$currentUser = if ($env:USERNAME) { $env:USERNAME } else { [Environment]::UserName }
$outlookPath = if (Test-IsWindows) { Find-OutlookExecutable } else { $null }
$chromePath = if (Test-IsWindows) {
    Find-FirstExistingPath @(
        (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application\chrome.exe')
    )
} else { $null }
$drivePath = if (Test-IsWindows) {
    Find-FirstExistingPath @(
        (Join-Path $env:ProgramFiles 'Google\Drive File Stream\GoogleDriveFS.exe')
    )
} else { $null }

Write-Host ''
Write-Host 'Outlook and app sign-in'
Write-Host "Windows user: $currentUser"
if ($WorkEmail) { Write-Host "Work email to use: $WorkEmail" }
Write-Host 'Enter your password and MFA code yourself. This script does not collect them.'
Write-Host ''
Write-Host 'Checklist:'
Write-Host '1. Open Outlook and sign in.'
Write-Host '2. Wait for mail to load, then send and receive a test email.'
Write-Host '3. Check shared mailboxes, calendar, signature and default From address.'
Write-Host '4. Sign in to Google Drive for Desktop if required.'
Write-Host '5. Sign in to Chrome only if browser sync is approved.'
Write-Host '6. Confirm Teams is signed in with the correct work account.'

if ($DryRun) {
    Write-Host ''
    Write-Host 'DryRun complete. No apps were opened and no sign-in was attempted.'
    Write-Host "Outlook executable found: $([bool]$outlookPath)"
    Write-Host "Chrome executable found: $([bool]$chromePath)"
    Write-Host "Google Drive executable found: $([bool]$drivePath)"
    exit 0
}

if (-not (Test-IsWindows)) {
    throw 'Outlook sign-in launch must run on the Windows PC.'
}

if ($outlookPath) {
    Start-Process -FilePath $outlookPath
    Write-Host 'Outlook opened. Complete sign-in and MFA in Outlook.'
}
else {
    Start-Process 'https://outlook.office.com/'
    Write-Warning 'Classic Outlook was not found, so Outlook on the web was opened instead. Install Microsoft 365 Apps if desktop Outlook is required.'
}

if ($OpenAppSignIns) {
    if ($drivePath) {
        Start-Process -FilePath $drivePath
        Write-Host 'Google Drive for Desktop opened. Complete sign-in yourself if required.'
    }
    else {
        Write-Warning 'Google Drive for Desktop executable was not found.'
    }

    if ($chromePath) {
        Start-Process -FilePath $chromePath
        Write-Host 'Chrome opened. Sign in only if browser sync is approved.'
    }
    else {
        Write-Warning 'Chrome executable was not found.'
    }

    $teamsCommand = Get-Command ms-teams.exe -ErrorAction SilentlyContinue
    if ($null -ne $teamsCommand) {
        Start-Process -FilePath $teamsCommand.Source
        Write-Host 'Teams opened. Confirm the correct work account.'
    }
    else {
        Write-Warning 'Teams executable was not found in PATH. Open Teams from the Start menu.'
    }
}

Read-Host 'Press Enter after Outlook sign-in is complete' | Out-Null
$profileConfigured = Test-OutlookProfileConfigured
$status = [ordered]@{
    TimestampUtc = [datetime]::UtcNow.ToString('o')
    ComputerName = $env:COMPUTERNAME
    WindowsUser = $currentUser
    OutlookExecutableFound = [bool]$outlookPath
    OutlookProfileDetected = [bool]$profileConfigured
    ManualSignInStepCompleted = $true
}
$statusDirectory = Split-Path -Parent $StatusPath
if ($statusDirectory -and -not (Test-Path -LiteralPath $statusDirectory)) {
    New-Item -ItemType Directory -Path $statusDirectory -Force | Out-Null
}
$status | ConvertTo-Json | Set-Content -LiteralPath $StatusPath -Encoding UTF8

if ($profileConfigured) {
    Write-Host 'Outlook profile detected.'
}
else {
    Write-Warning 'No classic Outlook profile was detected yet. Confirm mail is loading in Outlook, or check whether new Outlook or Outlook on the web was used.'
}
Write-Host "Status written to: $StatusPath"

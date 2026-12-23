<#
.SYNOPSIS
Plans or applies rollback from a local account provisioning journal.

.DESCRIPTION
DryRun is the default. Apply removes only local group memberships recorded in
the journal and disables local users recorded as created by that run. Apps
installed by the run are kept by default because other users may need them.
Deleting created users, created groups or installed apps requires explicit
switches.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)][string]$JournalPath,
    [ValidateSet('DryRun', 'Apply')][string]$Mode = 'DryRun',
    [switch]$RemoveCreatedUsers,
    [switch]$RemoveCreatedGroups,
    [switch]$RemoveInstalledApps,
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'AccountProvisioning.psm1') -Force

function Test-IsWindows {
    return [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT
}

function Test-IsLocalAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

$entries = @(Read-ProvisioningJournal -Path $JournalPath)
$plan = @(Get-RollbackPlan -JournalEntries $entries)

Write-Host ''
Write-Host "Local provisioning rollback - $Mode"
Write-Host "Journal: $JournalPath"
$plan | Format-Table Action, Username, GroupName, WingetId, ComputerName, SourceRunId -AutoSize | Out-String -Width 220 | Write-Host

if ($Mode -eq 'DryRun') {
    Write-Host 'DryRun complete. No local account changes were made.'
    Write-Host 'Default Apply rollback disables created users. It does not delete users, groups or installed apps.'
    exit 0
}

if (-not (Test-IsWindows)) {
    throw 'Apply mode must run on the Windows PC where the local accounts were created.'
}
if (-not (Test-IsLocalAdministrator)) {
    throw 'Apply mode requires PowerShell running as local administrator.'
}
foreach ($commandName in @('Remove-LocalGroupMember', 'Disable-LocalUser', 'Remove-LocalUser', 'Get-LocalGroupMember', 'Remove-LocalGroup')) {
    if (-not (Get-Command $commandName -ErrorAction SilentlyContinue)) {
        throw "Required LocalAccounts cmdlet not found: $commandName"
    }
}

if (-not $Force -and -not $PSCmdlet.ShouldProcess($env:COMPUTERNAME, "Apply local rollback from $JournalPath")) {
    Write-Host 'Rollback cancelled. No changes were made.'
    exit 0
}

$failures = 0
foreach ($item in $plan) {
    try {
        switch ($item.Action) {
            'RemoveGroupMembership' {
                if ($PSCmdlet.ShouldProcess("$($item.GroupName) -> $($item.Username)", 'Remove local group membership')) {
                    Remove-LocalGroupMember -Group $item.GroupName -Member $item.Username -ErrorAction Stop
                    Write-Host "Removed $($item.Username) from $($item.GroupName)"
                }
            }
            'DisableCreatedUser' {
                if ($RemoveCreatedUsers) {
                    if ($PSCmdlet.ShouldProcess($item.Username, 'Delete created local user')) {
                        Remove-LocalUser -Name $item.Username -ErrorAction Stop
                        Write-Host "Deleted created local user: $($item.Username)"
                    }
                }
                elseif ($PSCmdlet.ShouldProcess($item.Username, 'Disable created local user')) {
                    Disable-LocalUser -Name $item.Username -ErrorAction Stop
                    Write-Host "Disabled created local user: $($item.Username)"
                }
            }
            'RemoveCreatedGroupIfEmpty' {
                if (-not $RemoveCreatedGroups) {
                    Write-Host "Kept created local group '$($item.GroupName)'. Use -RemoveCreatedGroups to remove it if empty."
                }
                else {
                    $members = @(Get-LocalGroupMember -Group $item.GroupName -ErrorAction Stop)
                    if ($members.Count -gt 0) {
                        Write-Warning "Kept local group '$($item.GroupName)' because it still has $($members.Count) member(s)."
                    }
                    elseif ($PSCmdlet.ShouldProcess($item.GroupName, 'Delete empty created local group')) {
                        Remove-LocalGroup -Name $item.GroupName -ErrorAction Stop
                        Write-Host "Deleted empty created local group: $($item.GroupName)"
                    }
                }
            }
            'RemoveInstalledApp' {
                if (-not $RemoveInstalledApps) {
                    Write-Host "Kept installed app '$($item.WingetId)'. Use -RemoveInstalledApps to uninstall it."
                }
                elseif (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
                    throw 'winget.exe is required to uninstall apps.'
                }
                elseif ($PSCmdlet.ShouldProcess($item.WingetId, 'Uninstall app with winget')) {
                    & winget.exe uninstall --id $item.WingetId --exact --silent --accept-source-agreements --disable-interactivity
                    if ($LASTEXITCODE -ne 0) { throw "winget uninstall exited with code $LASTEXITCODE." }
                    Write-Host "Uninstalled app: $($item.WingetId)"
                }
            }
            default {
                Write-Warning "Ignoring unknown journal action for $($item.Username)."
            }
        }
    }
    catch {
        $failures++
        Write-Warning "Rollback failed for $($item.Username) $($item.GroupName): $($_.Exception.Message)"
    }
}

if ($failures -gt 0) { exit 3 }
Write-Host 'Rollback complete.'

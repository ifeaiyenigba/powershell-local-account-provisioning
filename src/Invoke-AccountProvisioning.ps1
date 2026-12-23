<#
.SYNOPSIS
Safely plans or applies local Windows account and workstation app provisioning.

.DESCRIPTION
No domain or directory service is required. DryRun is the default and never
changes the PC. Apply mode runs on one standalone or workgroup Windows PC,
requires local administrator rights, and uses the built-in LocalAccounts
cmdlets. It can also download and install approved apps with winget, including
Chrome, Google Drive for Desktop, Microsoft 365 Apps with Outlook, Teams, Zoom
and utilities. Outlook sign-in is a manual first-logon step for the account
owner. Passwords are never read from CSV or written to logs. New accounts are
disabled unless -EnableAccount and a SecureString temporary password are
supplied.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)][string]$CsvPath,
    [Parameter(Mandatory)][string]$ConfigPath,
    [ValidateSet('DryRun', 'Apply')][string]$Mode = 'DryRun',
    [string]$MockStatePath,
    [string]$OutputDirectory = (Join-Path (Get-Location) 'output'),
    [string]$PlanCsvPath,
    [string]$PlanJsonPath,
    [string]$LogPath,
    [string]$JournalPath,
    [string]$AppPlanCsvPath,
    [string]$AppPlanJsonPath,
    [string]$OutlookChecklistPath,
    [securestring]$TemporaryPassword,
    [switch]$EnableAccount,
    [switch]$SkipApps,
    [switch]$SkipOutlookSignIn,
    [switch]$LaunchOutlookSignIn,
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'AccountProvisioning.psm1') -Force

function Test-IsWindows {
    return [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT
}

function Get-ConfigValue {
    param($Config, [string]$Name, $Default = $null)
    $property = $Config.PSObject.Properties[$Name]
    if ($null -eq $property) { return $Default }
    return $property.Value
}

function Test-IsLocalAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function ConvertTo-BooleanValue {
    param($Value, [bool]$Default = $false)
    if ($null -eq $Value) { return $Default }
    if ($Value -is [bool]) { return $Value }
    $parsed = $false
    if ([bool]::TryParse([string]$Value, [ref]$parsed)) { return $parsed }
    return $Default
}

function Get-InstalledWingetAppIds {
    param([object[]]$AppCatalogEntries = @())

    $installed = @()
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) { return $installed }
    foreach ($entry in $AppCatalogEntries) {
        $wingetId = [string]$entry.WingetId
        if (-not $wingetId) { continue }
        $output = & winget.exe list --id $wingetId --exact --accept-source-agreements 2>$null
        if ($LASTEXITCODE -eq 0 -and ($output -join "`n") -match [regex]::Escape($wingetId)) {
            $installed += $wingetId
        }
    }
    return @($installed | Select-Object -Unique)
}

function Test-AppVerifyPaths {
    param([string[]]$VerifyPaths = @())
    foreach ($path in @($VerifyPaths)) {
        $expanded = [Environment]::ExpandEnvironmentVariables($path)
        if (Test-Path -LiteralPath $expanded) { return $true }
    }
    return $false
}

$runId = '{0}-{1}' -f ([datetime]::UtcNow.ToString('yyyyMMddHHmmss')), ([guid]::NewGuid().ToString('N').Substring(0, 8))
if (-not (Test-Path -LiteralPath $OutputDirectory)) {
    New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
}
if (-not $PlanCsvPath) { $PlanCsvPath = Join-Path $OutputDirectory "$runId-plan.csv" }
if (-not $PlanJsonPath) { $PlanJsonPath = Join-Path $OutputDirectory "$runId-plan.json" }
if (-not $LogPath) { $LogPath = Join-Path $OutputDirectory "$runId.log.jsonl" }
if (-not $JournalPath) { $JournalPath = Join-Path $OutputDirectory "$runId-journal.jsonl" }
if (-not $AppPlanCsvPath) { $AppPlanCsvPath = Join-Path $OutputDirectory "$runId-app-plan.csv" }
if (-not $AppPlanJsonPath) { $AppPlanJsonPath = Join-Path $OutputDirectory "$runId-app-plan.json" }
if (-not $OutlookChecklistPath) { $OutlookChecklistPath = Join-Path $OutputDirectory "$runId-outlook-sign-in-checklist.md" }

if ($EnableAccount -and $null -eq $TemporaryPassword) {
    throw '-EnableAccount requires -TemporaryPassword as a SecureString. Accounts are disabled by default.'
}
if ($Mode -eq 'DryRun' -and $EnableAccount) {
    Write-Warning 'DryRun mode: -EnableAccount is ignored and no account will be changed.'
}

$config = Read-ProvisioningConfig -Path $ConfigPath
$requests = @(Read-ProvisioningRequests -Path $CsvPath)
$existingUsers = @()
$existingGroups = @()
$installedAppIds = @()
$requireExistingGroups = $false
$installAppsEnabled = (ConvertTo-BooleanValue (Get-ConfigValue -Config $config -Name 'InstallApps' -Default $true) $true) -and -not $SkipApps

if ($Mode -eq 'DryRun') {
    $mockState = Read-MockState -Path $MockStatePath
    $existingUsers = @($mockState.ExistingUsers)
    $existingGroups = @($mockState.ExistingGroups)
    $installedAppIds = @($mockState.InstalledApps)
    $requireExistingGroups = -not [string]::IsNullOrWhiteSpace($MockStatePath)
}
else {
    if (-not (Test-IsWindows)) {
        throw 'Apply mode must run on the Windows PC where the local accounts will be created.'
    }
    if (-not (Test-IsLocalAdministrator)) {
        throw 'Apply mode requires PowerShell running as local administrator.'
    }
    foreach ($commandName in @('Get-LocalUser', 'New-LocalUser', 'Disable-LocalUser', 'Get-LocalGroup', 'New-LocalGroup', 'Add-LocalGroupMember', 'Get-LocalGroupMember')) {
        if (-not (Get-Command $commandName -ErrorAction SilentlyContinue)) {
            throw "Required LocalAccounts cmdlet not found: $commandName"
        }
    }

    $existingGroups = @(Get-LocalGroup | Select-Object -ExpandProperty Name)
    $membershipByUsername = @{}
    foreach ($groupName in $existingGroups) {
        try {
            foreach ($member in @(Get-LocalGroupMember -Group $groupName -ErrorAction Stop)) {
                $memberName = ([string]$member.Name -split '\\')[-1].ToLowerInvariant()
                if (-not $membershipByUsername.ContainsKey($memberName)) {
                    $membershipByUsername[$memberName] = @()
                }
                $membershipByUsername[$memberName] += $groupName
            }
        }
        catch {
            Write-Warning "Could not read members of local group '$groupName': $($_.Exception.Message)"
        }
    }

    foreach ($request in $requests) {
        $username = $request.Username
        if ([string]::IsNullOrWhiteSpace($username)) {
            $username = ConvertTo-SafeUsername -FirstName $request.FirstName -LastName $request.LastName
        }
        $localUser = Get-LocalUser -Name $username -ErrorAction SilentlyContinue
        if ($null -ne $localUser) {
            $groups = if ($membershipByUsername.ContainsKey($username)) { @($membershipByUsername[$username]) } else { @() }
            $existingUsers += [pscustomobject]@{
                Username = $localUser.Name
                Enabled  = [bool]$localUser.Enabled
                Groups   = $groups
                OutlookProfileConfigured = $false
            }
        }
    }
    $requireExistingGroups = $true
}

$plan = @(Get-ProvisioningPlan -Requests $requests -Config $config -ExistingUsers $existingUsers -ExistingGroups $existingGroups -RequireExistingGroups:$requireExistingGroups)
Export-ProvisioningPlan -Plan $plan -CsvPath $PlanCsvPath -JsonPath $PlanJsonPath
$appPlan = if ($installAppsEnabled) {
    @(Get-AppProvisioningPlan -UserPlan $plan -Config $config -InstalledAppIds $installedAppIds)
} else { @() }
Export-AppProvisioningPlan -Plan $appPlan -CsvPath $AppPlanCsvPath -JsonPath $AppPlanJsonPath
$outlookSignInPlan = if ($SkipOutlookSignIn) { @() } else {
    @(Get-OutlookSignInPlan -UserPlan $plan -Config $config -ExistingUsers $existingUsers)
}
if (@($outlookSignInPlan).Count -gt 0) {
    $checklistComputer = [string](Get-ConfigValue -Config $config -Name 'TargetComputerName' -Default '')
    New-OutlookSignInChecklist -SignInPlan $outlookSignInPlan -Path $OutlookChecklistPath -ComputerName $checklistComputer
}

Write-ProvisioningLog -Path $LogPath -RunId $runId -Level 'Information' -Message 'Local account provisioning plan created.' -Data @{
    Mode = $Mode
    CsvPath = $CsvPath
    ConfigPath = $ConfigPath
    PlanCsvPath = $PlanCsvPath
    RowCount = $plan.Count
    AppCount = @($appPlan).Count
    OutlookSignInCount = @($outlookSignInPlan).Count
}

foreach ($item in $plan) {
    foreach ($warning in @($item.Warnings)) {
        Write-Warning "Row $($item.RowNumber) $($item.Username): $warning"
        Write-ProvisioningLog -Path $LogPath -RunId $runId -Level 'Warning' -Message $warning -Data @{ Username = $item.Username }
    }
    foreach ($errorMessage in @($item.Errors)) {
        Write-Warning "Row $($item.RowNumber) $($item.Username): $errorMessage"
        Write-ProvisioningLog -Path $LogPath -RunId $runId -Level 'Error' -Message $errorMessage -Data @{ Username = $item.Username }
    }
}

$summary = $plan | Group-Object Action | Sort-Object Name | ForEach-Object {
    [pscustomobject]@{ Action = $_.Name; Count = $_.Count }
}
$groupsToCreate = @($plan | ForEach-Object { @($_.GroupsToCreate) } | Select-Object -Unique)

Write-Host ''
Write-Host "PowerShell Local Account Provisioning - $Mode"
Write-Host "Run ID: $runId"
$plan | Format-Table Username, FullName, Department, ComputerName, Action, @{ Name = 'GroupsToAdd'; Expression = { @($_.GroupsToAdd) -join ', ' } } -AutoSize | Out-String -Width 220 | Write-Host
$summary | Format-Table -AutoSize | Out-String -Width 120 | Write-Host
if ($groupsToCreate.Count -gt 0) {
    Write-Host "Local groups to create: $($groupsToCreate -join ', ')"
}
if (@($appPlan).Count -gt 0) {
    Write-Host ''
    Write-Host 'Application plan'
    $appPlan | Format-Table DisplayName, WingetId, Scope, @{ Name = 'Profiles'; Expression = { @($_.Profiles) -join ', ' } }, Action -AutoSize | Out-String -Width 220 | Write-Host
}
if (@($outlookSignInPlan).Count -gt 0) {
    Write-Host 'Outlook sign-in plan'
    $outlookSignInPlan | Format-Table Username, WorkEmail, AppProfile, Action -AutoSize | Out-String -Width 200 | Write-Host
    Write-Host "Outlook checklist: $OutlookChecklistPath"
}
Write-Host "Plan CSV: $PlanCsvPath"
Write-Host "App plan CSV: $AppPlanCsvPath"
Write-Host "Plan JSON: $PlanJsonPath"
Write-Host "Log: $LogPath"

$invalidCount = @($plan | Where-Object Action -eq 'Invalid').Count + @($appPlan | Where-Object Action -eq 'Invalid').Count
if ($Mode -eq 'DryRun') {
    Write-Host 'DryRun complete. No local account or app changes were made.'
    if ($invalidCount -gt 0) { exit 2 }
    exit 0
}

if ($invalidCount -gt 0) {
    throw "Apply stopped because $invalidCount user or app row(s) failed validation. Review $PlanCsvPath and $AppPlanCsvPath."
}

$targetComputer = [string](Get-ConfigValue -Config $config -Name 'TargetComputerName' -Default '')
if ($targetComputer -and $env:COMPUTERNAME -ine $targetComputer) {
    throw "This PC is '$env:COMPUTERNAME', but the config target is '$targetComputer'. Run the batch on the correct PC or update the config."
}

$appsToInstall = @($appPlan | Where-Object Action -eq 'InstallApp')
if ($appsToInstall.Count -gt 0 -and -not (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
    throw 'App installation requires winget.exe from Microsoft App Installer. Install or update App Installer, then rerun. No changes were made.'
}

if (-not $Force -and -not $PSCmdlet.ShouldProcess($env:COMPUTERNAME, "Apply local account and app provisioning run $runId")) {
    Write-Host 'Apply cancelled. No changes were made.'
    exit 0
}

$groupDescriptions = Get-ConfigValue -Config $config -Name 'GroupDescriptions'
foreach ($groupName in $groupsToCreate) {
    if ($PSCmdlet.ShouldProcess($groupName, 'Create local group')) {
        $description = 'Created by Local Account Provisioning Toolkit.'
        if ($null -ne $groupDescriptions) {
            $descriptionProperty = $groupDescriptions.PSObject.Properties[$groupName]
            if ($null -ne $descriptionProperty -and $descriptionProperty.Value) {
                $description = [string]$descriptionProperty.Value
            }
        }
        New-LocalGroup -Name $groupName -Description $description -ErrorAction Stop | Out-Null
        Add-JournalEntry -Path $JournalPath -RunId $runId -Action 'CreatedGroup' -GroupName $groupName -ComputerName $env:COMPUTERNAME
        Write-ProvisioningLog -Path $LogPath -RunId $runId -Level 'Information' -Message 'Created local group.' -Data @{ GroupName = $groupName }
        Write-Host "Created local group: $groupName"
    }
}

$failures = 0
foreach ($item in $plan) {
    if ($item.Action -eq 'NoChange') {
        Write-Host "No change: $($item.Username)"
        continue
    }

    try {
        if ($item.Action -eq 'CreateLocalUser') {
            if ($PSCmdlet.ShouldProcess($item.Username, 'Create local Windows user')) {
                $newUserParameters = @{
                    Name                  = $item.Username
                    FullName              = $item.FullName
                    Description           = $item.Description
                    UserMayChangePassword = $true
                    PasswordNeverExpires  = $false
                    ErrorAction           = 'Stop'
                }
                if ($null -ne $TemporaryPassword) {
                    $newUserParameters.Password = $TemporaryPassword
                }
                else {
                    $newUserParameters.NoPassword = $true
                }
                if ($item.ExpiryDate) {
                    $newUserParameters.AccountExpires = [datetime]::ParseExact($item.ExpiryDate, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
                }
                New-LocalUser @newUserParameters | Out-Null
                Add-JournalEntry -Path $JournalPath -RunId $runId -Action 'CreatedUser' -Username $item.Username -ComputerName $env:COMPUTERNAME

                if (-not $EnableAccount) {
                    Disable-LocalUser -Name $item.Username -ErrorAction Stop
                }
                Write-ProvisioningLog -Path $LogPath -RunId $runId -Level 'Information' -Message 'Created local user.' -Data @{ Username = $item.Username; Enabled = [bool]$EnableAccount }
                Write-Host "Created local user: $($item.Username)"
            }
        }

        foreach ($groupName in @($item.GroupsToAdd)) {
            if ($PSCmdlet.ShouldProcess("$groupName <- $($item.Username)", 'Add local group membership')) {
                Add-LocalGroupMember -Group $groupName -Member $item.Username -ErrorAction Stop
                Add-JournalEntry -Path $JournalPath -RunId $runId -Action 'AddedGroupMembership' -Username $item.Username -GroupName $groupName -ComputerName $env:COMPUTERNAME
                Write-ProvisioningLog -Path $LogPath -RunId $runId -Level 'Information' -Message 'Added local group membership.' -Data @{ Username = $item.Username; GroupName = $groupName }
                Write-Host "Added $($item.Username) to $groupName"
            }
        }
    }
    catch {
        $failures++
        Write-Warning "Failed for $($item.Username): $($_.Exception.Message)"
        Write-ProvisioningLog -Path $LogPath -RunId $runId -Level 'Error' -Message 'Local provisioning failed for user.' -Data @{
            Username = $item.Username
            Error = $_.Exception.Message
        }
    }
}

foreach ($app in $appsToInstall) {
    try {
        if ($PSCmdlet.ShouldProcess("$($app.DisplayName) ($($app.WingetId))", 'Download and install app with winget')) {
            Write-Host "Installing $($app.DisplayName)..."
            $wingetArguments = @(
                'install',
                '--id', $app.WingetId,
                '--exact',
                '--silent',
                '--accept-package-agreements',
                '--accept-source-agreements',
                '--disable-interactivity'
            )
            if ($app.Scope -in @('Machine', 'User')) {
                $wingetArguments += @('--scope', $app.Scope.ToLowerInvariant())
            }
            $wingetOutput = & winget.exe @wingetArguments 2>&1
            $wingetExitCode = $LASTEXITCODE
            foreach ($line in @($wingetOutput)) {
                if ([string]$line) { Write-Host ([string]$line) }
            }
            if ($wingetExitCode -ne 0) {
                throw "winget exited with code $wingetExitCode."
            }

            $verified = $true
            if (@($app.VerifyPaths).Count -gt 0) {
                $verified = Test-AppVerifyPaths -VerifyPaths @($app.VerifyPaths)
            }
            Add-JournalEntry -Path $JournalPath -RunId $runId -Action 'InstalledApp' -ComputerName $env:COMPUTERNAME -AppKey $app.AppKey -WingetId $app.WingetId
            Write-ProvisioningLog -Path $LogPath -RunId $runId -Level 'Information' -Message 'Installed app with winget.' -Data @{
                AppKey = $app.AppKey
                WingetId = $app.WingetId
                VerifiedByPath = [bool]$verified
            }
            if ($verified) {
                Write-Host "Installed and verified: $($app.DisplayName)"
            }
            else {
                Write-Warning "Installed $($app.DisplayName), but the expected executable path was not found. Verify the app manually."
            }
        }
    }
    catch {
        $failures++
        Write-Warning "App install failed for $($app.DisplayName): $($_.Exception.Message)"
        Write-ProvisioningLog -Path $LogPath -RunId $runId -Level 'Error' -Message 'App install failed.' -Data @{
            AppKey = $app.AppKey
            WingetId = $app.WingetId
            Error = $_.Exception.Message
        }
    }
}

if (@($outlookSignInPlan | Where-Object Action -eq 'ManualSignInRequired').Count -gt 0) {
    Write-Host "Outlook sign-in is still required at first logon. Checklist: $OutlookChecklistPath"
    Write-ProvisioningLog -Path $LogPath -RunId $runId -Level 'Information' -Message 'Manual Outlook sign-in required at first logon.' -Data @{
        ChecklistPath = $OutlookChecklistPath
        UserCount = @($outlookSignInPlan | Where-Object Action -eq 'ManualSignInRequired').Count
    }
}

if ($LaunchOutlookSignIn) {
    $currentUsername = $env:USERNAME.ToLowerInvariant()
    $matchingUser = @($outlookSignInPlan | Where-Object { $_.Username -eq $currentUsername }) | Select-Object -First 1
    if ($null -eq $matchingUser) {
        Write-Warning 'Outlook sign-in was not launched because the current Windows user is not one of the provisioned users. Run Start-OutlookSignIn.ps1 after signing in as that user.'
    }
    else {
        $signInScript = Join-Path $PSScriptRoot 'Start-OutlookSignIn.ps1'
        & $signInScript -WorkEmail $matchingUser.WorkEmail -OpenAppSignIns
    }
}

Write-Host "Journal: $JournalPath"
if ($failures -gt 0) {
    Write-Warning "Apply finished with $failures failed user or app item(s). Review the log and journal before retrying."
    exit 3
}
Write-Host 'Apply complete.'

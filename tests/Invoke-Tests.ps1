[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $projectRoot 'src/AccountProvisioning.psm1') -Force

$passed = 0
$failed = 0

function Assert-Equal {
    param($Expected, $Actual, [string]$Name)
    if ($Expected -ne $Actual) {
        throw "$Name failed. Expected '$Expected', got '$Actual'."
    }
}

function Assert-True {
    param([bool]$Condition, [string]$Name)
    if (-not $Condition) { throw "$Name failed." }
}

function Invoke-Test {
    param([string]$Name, [scriptblock]$Body)
    try {
        & $Body
        $script:passed++
        Write-Host "[PASS] $Name"
    }
    catch {
        $script:failed++
        Write-Host "[FAIL] $Name - $($_.Exception.Message)"
    }
}

$config = Read-ProvisioningConfig -Path (Join-Path $projectRoot 'config/provisioning.example.json')
$mockState = Read-MockState -Path (Join-Path $projectRoot 'samples/mock-state.json')

Invoke-Test 'Generates a safe local username' {
    $username = ConvertTo-SafeUsername -FirstName 'Adaeze' -LastName "O'kafor-Smith"
    Assert-Equal 'a.okaforsmith' $username 'Generated username'
}

Invoke-Test 'Plans create, reconcile and no-change local accounts from mock state' {
    $requests = @(Read-ProvisioningRequests -Path (Join-Path $projectRoot 'samples/users.sample.csv'))
    $plan = @(Get-ProvisioningPlan -Requests $requests -Config $config -ExistingUsers $mockState.ExistingUsers -ExistingGroups $mockState.ExistingGroups -RequireExistingGroups)
    Assert-Equal 4 $plan.Count 'Plan row count'
    Assert-Equal 'AddMissingGroups' ($plan | Where-Object Username -eq 'a.okafor').Action 'Existing user reconciliation'
    Assert-Equal 'CreateLocalUser' ($plan | Where-Object Username -eq 't.bakare').Action 'New IT user'
    Assert-Equal 'NoChange' ($plan | Where-Object Username -eq 'm.bello').Action 'Existing complete user'
    Assert-Equal 'CreateLocalUser' ($plan | Where-Object Username -eq 'c.nwosu').Action 'New support user'
    Assert-True ((($plan | Where-Object Username -eq 't.bakare').GroupsToAdd) -contains 'Remote Desktop Users') 'Department group mapping'
}

Invoke-Test 'Plans missing local role groups for creation' {
    $requests = @(Read-ProvisioningRequests -Path (Join-Path $projectRoot 'samples/users.sample.csv'))
    $plan = @(Get-ProvisioningPlan -Requests $requests -Config $config -ExistingUsers $mockState.ExistingUsers -ExistingGroups $mockState.ExistingGroups -RequireExistingGroups)
    $groupsToCreate = @($plan | ForEach-Object { @($_.GroupsToCreate) } | Select-Object -Unique)
    Assert-True ($groupsToCreate -contains 'IT Support') 'IT Support group creation planned'
    Assert-True ($groupsToCreate -contains 'Customer Support') 'Customer Support group creation planned'
    Assert-True ($groupsToCreate -contains 'Printer Users') 'Printer Users group creation planned'
}

Invoke-Test 'Blocks Administrators, duplicates, wrong computer and bad dates' {
    $requests = @(Read-ProvisioningRequests -Path (Join-Path $projectRoot 'samples/users.invalid.csv'))
    $plan = @(Get-ProvisioningPlan -Requests $requests -Config $config -ExistingUsers $mockState.ExistingUsers -ExistingGroups $mockState.ExistingGroups -RequireExistingGroups)
    Assert-Equal 3 @($plan | Where-Object Action -eq 'Invalid').Count 'Invalid row count'
    Assert-True ((@($plan.Errors) -join ' ') -match 'Administrators group is blocked') 'Administrator block'
    Assert-True ((@($plan.Errors) -join ' ') -match 'Duplicate Username') 'Duplicate enforcement'
    Assert-True ((@($plan.Errors) -join ' ') -match 'does not match target computer') 'Computer enforcement'
    Assert-True ((@($plan.Errors) -join ' ') -match 'yyyy-MM-dd') 'Date enforcement'
    Assert-True ((@($plan.Errors) -join ' ') -match 'ExpiryDate must not be earlier') 'Expiry enforcement'
    Assert-True ((@($plan.Errors) -join ' ') -match 'AppProfile') 'App profile enforcement'
    Assert-True ((@($plan.Errors) -join ' ') -match 'WorkEmail') 'Work email enforcement'
}

Invoke-Test 'Rejects password columns in CSV' {
    $tempCsv = Join-Path ([IO.Path]::GetTempPath()) ('local-provisioning-secret-' + [guid]::NewGuid().ToString('N') + '.csv')
    try {
        Set-Content -LiteralPath $tempCsv -Value @(
            'FirstName,LastName,Department,Title,Password'
            'Test,User,IT,Engineer,do-not-store-this'
        ) -Encoding UTF8
        $threw = $false
        try { Read-ProvisioningRequests -Path $tempCsv | Out-Null }
        catch { $threw = $_.Exception.Message -match 'must not contain secret columns' }
        Assert-True $threw 'Secret column rejection'
    }
    finally {
        Remove-Item -LiteralPath $tempCsv -Force -ErrorAction SilentlyContinue
    }
}

Invoke-Test 'Rejects legacy domain columns in CSV' {
    $tempCsv = Join-Path ([IO.Path]::GetTempPath()) ('local-provisioning-legacy-' + [guid]::NewGuid().ToString('N') + '.csv')
    try {
        Set-Content -LiteralPath $tempCsv -Value @(
            'FirstName,LastName,Department,Title,SamAccountName'
            'Test,User,IT,Engineer,t.user'
        ) -Encoding UTF8
        $threw = $false
        try { Read-ProvisioningRequests -Path $tempCsv | Out-Null }
        catch { $threw = $_.Exception.Message -match 'legacy domain columns' }
        Assert-True $threw 'Legacy column rejection'
    }
    finally {
        Remove-Item -LiteralPath $tempCsv -Force -ErrorAction SilentlyContinue
    }
}

Invoke-Test 'Exports a readable local plan CSV and JSON' {
    $tempDirectory = Join-Path ([IO.Path]::GetTempPath()) ('local-provisioning-plan-' + [guid]::NewGuid().ToString('N'))
    try {
        $requests = @(Read-ProvisioningRequests -Path (Join-Path $projectRoot 'samples/users.sample.csv'))
        $plan = @(Get-ProvisioningPlan -Requests $requests -Config $config -ExistingUsers $mockState.ExistingUsers -ExistingGroups $mockState.ExistingGroups -RequireExistingGroups)
        $csvPath = Join-Path $tempDirectory 'plan.csv'
        $jsonPath = Join-Path $tempDirectory 'plan.json'
        Export-ProvisioningPlan -Plan $plan -CsvPath $csvPath -JsonPath $jsonPath
        Assert-True (Test-Path -LiteralPath $csvPath) 'Plan CSV exists'
        Assert-True (Test-Path -LiteralPath $jsonPath) 'Plan JSON exists'
        Assert-Equal 4 @(Import-Csv -LiteralPath $csvPath).Count 'Exported plan rows'
    }
    finally {
        Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-Test 'Builds local rollback actions in reverse journal order' {
    $entries = @(Read-ProvisioningJournal -Path (Join-Path $projectRoot 'samples/rollback-journal.sample.jsonl'))
    $rollback = @(Get-RollbackPlan -JournalEntries $entries)
    Assert-Equal 7 $rollback.Count 'Rollback action count'
    Assert-Equal 'RemoveInstalledApp' $rollback[0].Action 'Last journal entry rolls back first'
    Assert-Equal 'Microsoft.Office' $rollback[0].WingetId 'Installed app rollback target'
    Assert-Equal 'RemoveCreatedGroupIfEmpty' $rollback[-1].Action 'Created group handled last'
}

Invoke-Test 'Generated username collisions receive a numeric suffix' {
    $requests = @(
        [pscustomobject]@{ RowNumber = 2; FirstName = 'Ada'; LastName = 'Okafor'; Username = ''; Department = 'Finance'; Title = 'Analyst'; ComputerName = 'WS-LAGOS-01'; Location = ''; StartDate = ''; ExpiryDate = ''; Groups = @() }
        [pscustomobject]@{ RowNumber = 3; FirstName = 'Amara'; LastName = 'Okafor'; Username = ''; Department = 'Finance'; Title = 'Analyst'; ComputerName = 'WS-LAGOS-01'; Location = ''; StartDate = ''; ExpiryDate = ''; Groups = @() }
    )
    $plan = @(Get-ProvisioningPlan -Requests $requests -Config $config -ExistingUsers @() -ExistingGroups $mockState.ExistingGroups -RequireExistingGroups)
    Assert-Equal 'a.okafor' $plan[0].Username 'First generated username'
    Assert-Equal 'a.okafor2' $plan[1].Username 'Collision username'
}

Invoke-Test 'Plans app downloads by profile and skips installed apps' {
    $requests = @(Read-ProvisioningRequests -Path (Join-Path $projectRoot 'samples/users.sample.csv'))
    $userPlan = @(Get-ProvisioningPlan -Requests $requests -Config $config -ExistingUsers $mockState.ExistingUsers -ExistingGroups $mockState.ExistingGroups -RequireExistingGroups)
    $appPlan = @(Get-AppProvisioningPlan -UserPlan $userPlan -Config $config -InstalledAppIds $mockState.InstalledApps)
    Assert-Equal 'SkipInstalled' ($appPlan | Where-Object AppKey -eq 'Chrome').Action 'Chrome already installed'
    Assert-Equal 'SkipInstalled' ($appPlan | Where-Object AppKey -eq 'SevenZip').Action '7-Zip already installed'
    Assert-Equal 'InstallApp' ($appPlan | Where-Object AppKey -eq 'GoogleDrive').Action 'Google Drive install planned'
    Assert-Equal 'InstallApp' ($appPlan | Where-Object AppKey -eq 'Microsoft365Apps').Action 'Microsoft 365 and Outlook install planned'
    Assert-Equal 'InstallApp' ($appPlan | Where-Object AppKey -eq 'VSCode').Action 'IT profile app planned'
    Assert-Equal 1 @($appPlan | Where-Object AppKey -eq 'Chrome').Count 'Apps are deduplicated across profiles'
}

Invoke-Test 'Rejects unknown apps in an app profile' {
    $badConfig = $config | ConvertTo-Json -Depth 12 | ConvertFrom-Json
    $badConfig.AppProfiles.Standard = @('Chrome', 'UnknownApp')
    $requests = @(Read-ProvisioningRequests -Path (Join-Path $projectRoot 'samples/users.sample.csv'))
    $userPlan = @(Get-ProvisioningPlan -Requests $requests -Config $badConfig -ExistingUsers $mockState.ExistingUsers -ExistingGroups $mockState.ExistingGroups -RequireExistingGroups)
    $appPlan = @(Get-AppProvisioningPlan -UserPlan $userPlan -Config $badConfig -InstalledAppIds $mockState.InstalledApps)
    $unknown = $appPlan | Where-Object AppKey -eq 'UnknownApp'
    Assert-Equal 'Invalid' $unknown.Action 'Unknown app invalid'
    Assert-True ((@($unknown.Errors) -join ' ') -match 'not defined in AppCatalog') 'Unknown app error'
}

Invoke-Test 'Plans manual Outlook sign-in without collecting credentials' {
    $requests = @(Read-ProvisioningRequests -Path (Join-Path $projectRoot 'samples/users.sample.csv'))
    $userPlan = @(Get-ProvisioningPlan -Requests $requests -Config $config -ExistingUsers $mockState.ExistingUsers -ExistingGroups $mockState.ExistingGroups -RequireExistingGroups)
    $signInPlan = @(Get-OutlookSignInPlan -UserPlan $userPlan -Config $config -ExistingUsers $mockState.ExistingUsers)
    Assert-Equal 'ManualSignInRequired' ($signInPlan | Where-Object Username -eq 't.bakare').Action 'New user Outlook sign-in'
    Assert-Equal 'AlreadyConfigured' ($signInPlan | Where-Object Username -eq 'm.bello').Action 'Existing Outlook profile'
    Assert-True ((($signInPlan | Where-Object Username -eq 't.bakare').Reason) -match 'never collects') 'Credential safety wording'
}

Invoke-Test 'Exports app plan and Outlook checklist' {
    $tempDirectory = Join-Path ([IO.Path]::GetTempPath()) ('local-provisioning-apps-' + [guid]::NewGuid().ToString('N'))
    try {
        $requests = @(Read-ProvisioningRequests -Path (Join-Path $projectRoot 'samples/users.sample.csv'))
        $userPlan = @(Get-ProvisioningPlan -Requests $requests -Config $config -ExistingUsers $mockState.ExistingUsers -ExistingGroups $mockState.ExistingGroups -RequireExistingGroups)
        $appPlan = @(Get-AppProvisioningPlan -UserPlan $userPlan -Config $config -InstalledAppIds $mockState.InstalledApps)
        $signInPlan = @(Get-OutlookSignInPlan -UserPlan $userPlan -Config $config -ExistingUsers $mockState.ExistingUsers)
        $appCsv = Join-Path $tempDirectory 'app-plan.csv'
        $appJson = Join-Path $tempDirectory 'app-plan.json'
        $checklist = Join-Path $tempDirectory 'outlook-checklist.md'
        Export-AppProvisioningPlan -Plan $appPlan -CsvPath $appCsv -JsonPath $appJson
        New-OutlookSignInChecklist -SignInPlan $signInPlan -Path $checklist -ComputerName 'WS-LAGOS-01'
        Assert-True (Test-Path -LiteralPath $appCsv) 'App plan CSV exists'
        Assert-True (Test-Path -LiteralPath $appJson) 'App plan JSON exists'
        Assert-True ((Get-Content -LiteralPath $checklist -Raw) -match 'Open Outlook and sign in personally') 'Outlook checklist content'
    }
    finally {
        Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }
}


Write-Host ''
Write-Host "Tests complete: $passed passed, $failed failed."
if ($failed -gt 0) { exit 1 }

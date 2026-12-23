Set-StrictMode -Version Latest

function ConvertTo-SafeUsername {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FirstName,
        [Parameter(Mandatory)][string]$LastName
    )

    $first = ($FirstName.Trim().ToLowerInvariant() -replace '[^a-z0-9]', '')
    $last = ($LastName.Trim().ToLowerInvariant() -replace '[^a-z0-9]', '')
    if ([string]::IsNullOrWhiteSpace($first) -or [string]::IsNullOrWhiteSpace($last)) {
        throw 'FirstName and LastName must contain letters or numbers.'
    }

    $candidate = '{0}.{1}' -f $first.Substring(0, 1), $last
    if ($candidate.Length -gt 20) {
        $candidate = $candidate.Substring(0, 20).TrimEnd('.')
    }
    return $candidate
}

function Get-ObjectPropertyValue {
    param(
        [Parameter(Mandatory)]$InputObject,
        [Parameter(Mandatory)][string]$Name,
        $Default = $null
    )

    if ($null -eq $InputObject) { return $Default }
    if ($InputObject -is [System.Collections.IDictionary]) {
        if ($InputObject.Contains($Name)) { return $InputObject[$Name] }
        return $Default
    }
    $property = $InputObject.PSObject.Properties[$Name]
    if ($null -eq $property) { return $Default }
    return $property.Value
}

function ConvertTo-StringArray {
    param($Value)

    if ($null -eq $Value) { return @() }
    if ($Value -is [string]) {
        return @($Value -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }
    return @($Value | ForEach-Object { [string]$_ } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function ConvertTo-BooleanValue {
    param($Value, [bool]$Default = $false)

    if ($null -eq $Value) { return $Default }
    if ($Value -is [bool]) { return $Value }
    $parsed = $false
    if ([bool]::TryParse([string]$Value, [ref]$parsed)) { return $parsed }
    return $Default
}

function Read-ProvisioningConfig {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Config file not found: $Path"
    }
    $config = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    foreach ($required in @('DepartmentGroupMap', 'AllowedGroups')) {
        if ($null -eq (Get-ObjectPropertyValue -InputObject $config -Name $required)) {
            throw "Config is missing required property: $required"
        }
    }
    return $config
}

function Read-ProvisioningRequests {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "CSV file not found: $Path"
    }

    $rows = @(Import-Csv -LiteralPath $Path)
    if ($rows.Count -eq 0) {
        throw 'CSV contains no data rows.'
    }

    $headers = @($rows[0].PSObject.Properties.Name)
    $secretHeaders = @($headers | Where-Object { $_ -match '(?i)password|secret|token|credential' })
    if ($secretHeaders.Count -gt 0) {
        throw "CSV must not contain secret columns: $($secretHeaders -join ', ')"
    }

    $legacyHeaders = @($headers | Where-Object { $_ -in @('SamAccountName', 'UserPrincipalName', 'ManagerSamAccountName', 'TargetOu', 'OU') })
    if ($legacyHeaders.Count -gt 0) {
        throw "CSV contains legacy domain columns: $($legacyHeaders -join ', '). Use Username and ComputerName for local account provisioning."
    }

    foreach ($required in @('FirstName', 'LastName', 'Department', 'Title')) {
        if ($headers -notcontains $required) {
            throw "CSV is missing required column: $required"
        }
    }

    $requests = @()
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $row = $rows[$i]
        $requests += [pscustomobject]@{
            RowNumber    = $i + 2
            FirstName    = ([string](Get-ObjectPropertyValue $row 'FirstName' '')).Trim()
            LastName     = ([string](Get-ObjectPropertyValue $row 'LastName' '')).Trim()
            Username     = ([string](Get-ObjectPropertyValue $row 'Username' '')).Trim().ToLowerInvariant()
            Department   = ([string](Get-ObjectPropertyValue $row 'Department' '')).Trim()
            Title        = ([string](Get-ObjectPropertyValue $row 'Title' '')).Trim()
            ComputerName = ([string](Get-ObjectPropertyValue $row 'ComputerName' '')).Trim()
            Location     = ([string](Get-ObjectPropertyValue $row 'Location' '')).Trim()
            StartDate    = ([string](Get-ObjectPropertyValue $row 'StartDate' '')).Trim()
            ExpiryDate   = ([string](Get-ObjectPropertyValue $row 'ExpiryDate' '')).Trim()
            Groups       = @(ConvertTo-StringArray (Get-ObjectPropertyValue $row 'Groups' ''))
            AppProfile   = ([string](Get-ObjectPropertyValue $row 'AppProfile' '')).Trim()
            WorkEmail    = ([string](Get-ObjectPropertyValue $row 'WorkEmail' '')).Trim().ToLowerInvariant()
        }
    }
    return $requests
}

function Read-MockState {
    [CmdletBinding()]
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return [pscustomobject]@{ ExistingUsers = @(); ExistingGroups = @(); InstalledApps = @() }
    }
    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Mock state file not found: $Path"
    }
    $state = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    return [pscustomobject]@{
        ExistingUsers  = @(Get-ObjectPropertyValue $state 'ExistingUsers' @())
        ExistingGroups = @(ConvertTo-StringArray (Get-ObjectPropertyValue $state 'ExistingGroups' @()))
        InstalledApps  = @(ConvertTo-StringArray (Get-ObjectPropertyValue $state 'InstalledApps' @()))
    }
}

function Get-ProvisioningPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Requests,
        [Parameter(Mandatory)]$Config,
        [object[]]$ExistingUsers = @(),
        [string[]]$ExistingGroups = @(),
        [switch]$RequireExistingGroups
    )

    $allowedGroups = @(ConvertTo-StringArray (Get-ObjectPropertyValue $Config 'AllowedGroups' @()))
    $defaultGroups = @(ConvertTo-StringArray (Get-ObjectPropertyValue $Config 'DefaultGroups' @()))
    $departmentGroupMap = Get-ObjectPropertyValue $Config 'DepartmentGroupMap'
    $targetComputerName = [string](Get-ObjectPropertyValue $Config 'TargetComputerName' '')
    $createMissingGroups = ConvertTo-BooleanValue (Get-ObjectPropertyValue $Config 'CreateMissingGroups' $false) $false
    $allowAdministratorGroup = ConvertTo-BooleanValue (Get-ObjectPropertyValue $Config 'AllowAdministratorGroup' $false) $false
    $defaultAppProfile = [string](Get-ObjectPropertyValue $Config 'DefaultAppProfile' 'Standard')
    $appProfiles = Get-ObjectPropertyValue $Config 'AppProfiles' $null

    $existingByUsername = @{}
    foreach ($user in @($ExistingUsers)) {
        $username = ([string](Get-ObjectPropertyValue $user 'Username' '')).Trim().ToLowerInvariant()
        if ($username) { $existingByUsername[$username] = $user }
    }

    $seenUsername = @{}
    $plan = @()

    foreach ($request in $Requests) {
        $errors = [System.Collections.Generic.List[string]]::new()
        $warnings = [System.Collections.Generic.List[string]]::new()

        foreach ($field in @('FirstName', 'LastName', 'Department', 'Title')) {
            if ([string]::IsNullOrWhiteSpace([string]$request.$field)) {
                $errors.Add("$field is required.")
            }
        }

        $username = $request.Username
        $generatedUsername = $false
        if ([string]::IsNullOrWhiteSpace($username) -and $request.FirstName -and $request.LastName) {
            try {
                $username = ConvertTo-SafeUsername -FirstName $request.FirstName -LastName $request.LastName
                $generatedUsername = $true
            }
            catch {
                $errors.Add($_.Exception.Message)
            }
        }

        if ($username -and $username -notmatch '^[a-z0-9][a-z0-9._-]{0,19}$') {
            $errors.Add("Username '$username' is invalid. Use 1 to 20 lowercase letters, numbers, dots, underscores or hyphens.")
        }

        if ($username -and $seenUsername.ContainsKey($username)) {
            if ($generatedUsername) {
                $baseUsername = $username
                $suffix = 2
                do {
                    $suffixText = [string]$suffix
                    $maxBaseLength = 20 - $suffixText.Length
                    $trimmedBase = if ($baseUsername.Length -gt $maxBaseLength) { $baseUsername.Substring(0, $maxBaseLength) } else { $baseUsername }
                    $username = "$trimmedBase$suffixText"
                    $suffix++
                } while ($seenUsername.ContainsKey($username))
                $warnings.Add("Generated username '$baseUsername' was already used in this CSV, so '$username' was planned instead.")
            }
            else {
                $errors.Add("Duplicate Username in CSV: $username")
            }
        }
        if ($username) { $seenUsername[$username] = $true }

        $computerName = if ($request.ComputerName) { $request.ComputerName } else { $targetComputerName }
        if ($targetComputerName -and $request.ComputerName -and $request.ComputerName -ine $targetComputerName) {
            $errors.Add("ComputerName '$($request.ComputerName)' does not match target computer '$targetComputerName'. Run this batch on the correct PC or split the CSV by computer.")
        }
        if ([string]::IsNullOrWhiteSpace($computerName)) {
            $warnings.Add('No target computer name was supplied. Apply mode will use the PC where the script runs.')
        }

        $departmentGroups = @(ConvertTo-StringArray (Get-ObjectPropertyValue $departmentGroupMap $request.Department @()))
        if ($departmentGroups.Count -eq 0) {
            $warnings.Add("No department group mapping for '$($request.Department)'.")
        }
        $plannedGroups = @($defaultGroups + $departmentGroups + @($request.Groups) | Select-Object -Unique)
        $groupsToCreate = @()

        foreach ($group in $plannedGroups) {
            if ($allowedGroups -notcontains $group) {
                $errors.Add("Group '$group' is not in AllowedGroups.")
            }
            if ($group -ieq 'Administrators' -and -not $allowAdministratorGroup) {
                $errors.Add('The local Administrators group is blocked. Set AllowAdministratorGroup to true in config only with explicit approval.')
            }
            if ($RequireExistingGroups -and $ExistingGroups -notcontains $group) {
                if ($createMissingGroups) {
                    $groupsToCreate += $group
                }
                else {
                    $errors.Add("Local group '$group' does not exist and CreateMissingGroups is false.")
                }
            }
        }
        $groupsToCreate = @($groupsToCreate | Select-Object -Unique)

        $parsedStartDate = $null
        $parsedExpiryDate = $null
        foreach ($dateField in @('StartDate', 'ExpiryDate')) {
            $dateValue = [string]$request.$dateField
            if ($dateValue) {
                $parsedDate = [datetime]::MinValue
                $validDate = [datetime]::TryParseExact(
                    $dateValue,
                    'yyyy-MM-dd',
                    [Globalization.CultureInfo]::InvariantCulture,
                    [Globalization.DateTimeStyles]::None,
                    [ref]$parsedDate
                )
                if (-not $validDate) {
                    $errors.Add("$dateField '$dateValue' must use yyyy-MM-dd.")
                }
                elseif ($dateField -eq 'StartDate') {
                    $parsedStartDate = $parsedDate
                }
                else {
                    $parsedExpiryDate = $parsedDate
                }
            }
        }
        if ($null -ne $parsedStartDate -and $null -ne $parsedExpiryDate -and $parsedExpiryDate -lt $parsedStartDate) {
            $errors.Add('ExpiryDate must not be earlier than StartDate.')
        }

        $existingUser = if ($username -and $existingByUsername.ContainsKey($username)) { $existingByUsername[$username] } else { $null }
        $existingMemberships = if ($null -ne $existingUser) {
            @(ConvertTo-StringArray (Get-ObjectPropertyValue $existingUser 'Groups' @()))
        } else { @() }
        $groupsToAdd = @($plannedGroups | Where-Object { $existingMemberships -notcontains $_ })

        $action = 'CreateLocalUser'
        $reason = 'Local user does not exist in the checked state.'
        if ($errors.Count -gt 0) {
            $action = 'Invalid'
            $reason = 'Validation failed. No change will be made for this row.'
        }
        elseif ($null -ne $existingUser -and $groupsToAdd.Count -gt 0) {
            $action = 'AddMissingGroups'
            $reason = 'Local user already exists. Only missing local group memberships will be added.'
        }
        elseif ($null -ne $existingUser) {
            $action = 'NoChange'
            $reason = 'Local user already exists with all planned group memberships.'
        }

        $appProfile = if ($request.PSObject.Properties['AppProfile'] -and $request.AppProfile) { [string]$request.AppProfile } else { $defaultAppProfile }
        if ($null -ne $appProfiles -and $null -eq $appProfiles.PSObject.Properties[$appProfile]) {
            $errors.Add("AppProfile '$appProfile' is not defined in config.")
        }
        $workEmail = if ($request.PSObject.Properties['WorkEmail']) { [string]$request.WorkEmail } else { '' }
        if ($workEmail -and $workEmail -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') {
            $errors.Add("WorkEmail '$workEmail' is not a valid email address.")
        }

        if ($errors.Count -gt 0) {
            $action = 'Invalid'
            $reason = 'Validation failed. No change will be made for this row.'
        }

        $descriptionParts = @($request.Department, $request.Title, $request.Location) | Where-Object { $_ }
        $plan += [pscustomobject]@{
            RowNumber       = $request.RowNumber
            Username        = $username
            FullName        = ('{0} {1}' -f $request.FirstName, $request.LastName).Trim()
            FirstName       = $request.FirstName
            LastName        = $request.LastName
            Department      = $request.Department
            Title           = $request.Title
            ComputerName    = $computerName
            Location        = $request.Location
            StartDate       = $request.StartDate
            ExpiryDate      = $request.ExpiryDate
            Description     = ($descriptionParts -join ' | ')
            AppProfile      = $appProfile
            WorkEmail       = $workEmail
            PlannedGroups   = $plannedGroups
            GroupsToCreate  = $groupsToCreate
            GroupsToAdd     = $groupsToAdd
            Action          = $action
            Reason          = $reason
            Errors          = @($errors)
            Warnings        = @($warnings)
        }
    }

    return $plan
}

function Write-ProvisioningLog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$RunId,
        [Parameter(Mandatory)][string]$Level,
        [Parameter(Mandatory)][string]$Message,
        [hashtable]$Data = @{}
    )

    $directory = Split-Path -Parent $Path
    if ($directory -and -not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    $entry = [ordered]@{
        TimestampUtc = [datetime]::UtcNow.ToString('o')
        RunId        = $RunId
        Level        = $Level
        Message      = $Message
        Data         = $Data
    }
    ($entry | ConvertTo-Json -Compress -Depth 8) | Add-Content -LiteralPath $Path -Encoding UTF8
}

function Export-ProvisioningPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Plan,
        [Parameter(Mandatory)][string]$CsvPath,
        [string]$JsonPath
    )

    foreach ($path in @($CsvPath, $JsonPath)) {
        if ($path) {
            $directory = Split-Path -Parent $path
            if ($directory -and -not (Test-Path -LiteralPath $directory)) {
                New-Item -ItemType Directory -Path $directory -Force | Out-Null
            }
        }
    }

    $flatPlan = foreach ($item in $Plan) {
        [pscustomobject]@{
            RowNumber      = $item.RowNumber
            Username       = $item.Username
            FullName       = $item.FullName
            Department     = $item.Department
            Title          = $item.Title
            ComputerName   = $item.ComputerName
            Location       = $item.Location
            StartDate      = $item.StartDate
            ExpiryDate     = $item.ExpiryDate
            Description    = $item.Description
            AppProfile     = $item.AppProfile
            WorkEmail      = $item.WorkEmail
            PlannedGroups  = (@($item.PlannedGroups) -join ';')
            GroupsToCreate = (@($item.GroupsToCreate) -join ';')
            GroupsToAdd    = (@($item.GroupsToAdd) -join ';')
            Action         = $item.Action
            Reason         = $item.Reason
            Errors         = (@($item.Errors) -join ' | ')
            Warnings       = (@($item.Warnings) -join ' | ')
        }
    }
    $flatPlan | Export-Csv -LiteralPath $CsvPath -NoTypeInformation -Encoding UTF8

    if ($JsonPath) {
        $Plan | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $JsonPath -Encoding UTF8
    }
}

function Add-JournalEntry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$RunId,
        [Parameter(Mandatory)][string]$Action,
        [string]$Username = '',
        [string]$GroupName = '',
        [string]$ComputerName = '',
        [string]$AppKey = '',
        [string]$WingetId = ''
    )

    $directory = Split-Path -Parent $Path
    if ($directory -and -not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }
    $entry = [ordered]@{
        TimestampUtc = [datetime]::UtcNow.ToString('o')
        RunId        = $RunId
        Action       = $Action
        Username     = $Username
        GroupName    = $GroupName
        ComputerName = $ComputerName
        AppKey       = $AppKey
        WingetId     = $WingetId
    }
    ($entry | ConvertTo-Json -Compress) | Add-Content -LiteralPath $Path -Encoding UTF8
}

function Read-ProvisioningJournal {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Journal file not found: $Path"
    }
    $entries = @()
    foreach ($line in Get-Content -LiteralPath $Path) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $entries += ($line | ConvertFrom-Json)
    }
    return $entries
}

function Get-RollbackPlan {
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$JournalEntries)

    $plan = @()
    $reversed = @($JournalEntries)
    [array]::Reverse($reversed)
    foreach ($entry in $reversed) {
        $username = [string](Get-ObjectPropertyValue $entry 'Username' '')
        $groupName = [string](Get-ObjectPropertyValue $entry 'GroupName' '')
        $computerName = [string](Get-ObjectPropertyValue $entry 'ComputerName' '')
        $appKey = [string](Get-ObjectPropertyValue $entry 'AppKey' '')
        $wingetId = [string](Get-ObjectPropertyValue $entry 'WingetId' '')
        switch ([string]$entry.Action) {
            'AddedGroupMembership' {
                $plan += [pscustomobject]@{ Action = 'RemoveGroupMembership'; Username = $username; GroupName = $groupName; ComputerName = $computerName; SourceRunId = [string]$entry.RunId }
            }
            'CreatedUser' {
                $plan += [pscustomobject]@{ Action = 'DisableCreatedUser'; Username = $username; GroupName = ''; ComputerName = $computerName; SourceRunId = [string]$entry.RunId }
            }
            'CreatedGroup' {
                $plan += [pscustomobject]@{ Action = 'RemoveCreatedGroupIfEmpty'; Username = ''; GroupName = $groupName; ComputerName = $computerName; SourceRunId = [string]$entry.RunId }
            }
            'InstalledApp' {
                $plan += [pscustomobject]@{ Action = 'RemoveInstalledApp'; Username = ''; GroupName = ''; ComputerName = $computerName; AppKey = $appKey; WingetId = $wingetId; SourceRunId = [string]$entry.RunId }
            }
            default {
                $plan += [pscustomobject]@{ Action = 'IgnoreUnknownJournalAction'; Username = $username; GroupName = $groupName; ComputerName = $computerName; AppKey = $appKey; WingetId = $wingetId; SourceRunId = [string]$entry.RunId }
            }
        }
    }
    return $plan
}

function Get-AppProvisioningPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$UserPlan,
        [Parameter(Mandatory)]$Config,
        [string[]]$InstalledAppIds = @()
    )

    $installApps = ConvertTo-BooleanValue (Get-ObjectPropertyValue $Config 'InstallApps' $true) $true
    if (-not $installApps) { return @() }

    $appProfiles = Get-ObjectPropertyValue $Config 'AppProfiles' $null
    $appCatalog = Get-ObjectPropertyValue $Config 'AppCatalog' $null
    if ($null -eq $appProfiles) { throw 'Config is missing AppProfiles.' }
    if ($null -eq $appCatalog) { throw 'Config is missing AppCatalog.' }

    $profilesByApp = @{}
    $profileErrors = @{}
    foreach ($item in @($UserPlan | Where-Object Action -ne 'Invalid')) {
        $profileProperty = $appProfiles.PSObject.Properties[$item.AppProfile]
        if ($null -eq $profileProperty) {
            $profileErrors[$item.AppProfile] = "AppProfile '$($item.AppProfile)' is not defined in config."
            continue
        }
        foreach ($appKey in @(ConvertTo-StringArray $profileProperty.Value)) {
            if (-not $profilesByApp.ContainsKey($appKey)) { $profilesByApp[$appKey] = @() }
            if ($profilesByApp[$appKey] -notcontains $item.AppProfile) {
                $profilesByApp[$appKey] += $item.AppProfile
            }
        }
    }

    $plan = @()
    foreach ($appKey in @($profilesByApp.Keys | Sort-Object)) {
        $catalogProperty = $appCatalog.PSObject.Properties[$appKey]
        $errors = [System.Collections.Generic.List[string]]::new()
        $warnings = [System.Collections.Generic.List[string]]::new()
        $displayName = $appKey
        $wingetId = ''
        $scope = 'Machine'
        $required = $false
        $verifyPaths = @()

        if ($null -eq $catalogProperty) {
            $errors.Add("App '$appKey' is not defined in AppCatalog.")
        }
        else {
            $catalogEntry = $catalogProperty.Value
            $displayName = [string](Get-ObjectPropertyValue $catalogEntry 'DisplayName' $appKey)
            $wingetId = [string](Get-ObjectPropertyValue $catalogEntry 'WingetId' '')
            $scope = [string](Get-ObjectPropertyValue $catalogEntry 'Scope' 'Machine')
            $required = ConvertTo-BooleanValue (Get-ObjectPropertyValue $catalogEntry 'Required' $false) $false
            $verifyPaths = @(ConvertTo-StringArray (Get-ObjectPropertyValue $catalogEntry 'VerifyPaths' @()))
            if ($wingetId -notmatch '^[A-Za-z0-9][A-Za-z0-9._+-]*$') {
                $errors.Add("WingetId '$wingetId' for app '$appKey' is invalid.")
            }
            if ($scope -notin @('Machine', 'User', 'Any')) {
                $errors.Add("Scope '$scope' for app '$appKey' must be Machine, User or Any.")
            }
        }

        $action = 'InstallApp'
        $reason = 'App is required by the selected profile and was not found in installed state.'
        if ($errors.Count -gt 0) {
            $action = 'Invalid'
            $reason = 'App validation failed. It will not be installed.'
        }
        elseif ($InstalledAppIds -contains $wingetId) {
            $action = 'SkipInstalled'
            $reason = 'App is already installed.'
        }

        $plan += [pscustomobject]@{
            AppKey      = $appKey
            DisplayName = $displayName
            WingetId    = $wingetId
            Scope       = $scope
            Required    = $required
            Profiles    = @($profilesByApp[$appKey] | Sort-Object)
            VerifyPaths = $verifyPaths
            Action      = $action
            Reason      = $reason
            Errors      = @($errors)
            Warnings    = @($warnings)
        }
    }

    foreach ($profileName in @($profileErrors.Keys)) {
        $plan += [pscustomobject]@{
            AppKey = ''
            DisplayName = "Profile: $profileName"
            WingetId = ''
            Scope = ''
            Required = $true
            Profiles = @($profileName)
            VerifyPaths = @()
            Action = 'Invalid'
            Reason = 'App profile validation failed.'
            Errors = @($profileErrors[$profileName])
            Warnings = @()
        }
    }

    return $plan
}

function Export-AppProvisioningPlan {
    [CmdletBinding()]
    param(
        [object[]]$Plan = @(),
        [Parameter(Mandatory)][string]$CsvPath,
        [string]$JsonPath
    )

    foreach ($path in @($CsvPath, $JsonPath)) {
        if ($path) {
            $directory = Split-Path -Parent $path
            if ($directory -and -not (Test-Path -LiteralPath $directory)) {
                New-Item -ItemType Directory -Path $directory -Force | Out-Null
            }
        }
    }

    $Plan = @($Plan | Where-Object { $null -ne $_ })
    $flatPlan = foreach ($item in @($Plan)) {
        [pscustomobject]@{
            AppKey      = $item.AppKey
            DisplayName = $item.DisplayName
            WingetId    = $item.WingetId
            Scope       = $item.Scope
            Required    = $item.Required
            Profiles    = (@($item.Profiles) -join ';')
            Action      = $item.Action
            Reason      = $item.Reason
            Errors      = (@($item.Errors) -join ' | ')
            Warnings    = (@($item.Warnings) -join ' | ')
        }
    }
    if (@($flatPlan).Count -eq 0) {
        Set-Content -LiteralPath $CsvPath -Value 'AppKey,DisplayName,WingetId,Scope,Required,Profiles,Action,Reason,Errors,Warnings' -Encoding UTF8
    }
    else {
        $flatPlan | Export-Csv -LiteralPath $CsvPath -NoTypeInformation -Encoding UTF8
    }
    if ($JsonPath) {
        if (@($Plan).Count -eq 0) {
            Set-Content -LiteralPath $JsonPath -Value '[]' -Encoding UTF8
        }
        else {
            @($Plan) | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $JsonPath -Encoding UTF8
        }
    }
}

function Get-OutlookSignInPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$UserPlan,
        [Parameter(Mandatory)]$Config,
        [object[]]$ExistingUsers = @()
    )

    $outlookConfig = Get-ObjectPropertyValue $Config 'OutlookSignIn' $null
    $enabled = if ($null -eq $outlookConfig) { $true } else { ConvertTo-BooleanValue (Get-ObjectPropertyValue $outlookConfig 'Enabled' $true) $true }
    if (-not $enabled) { return @() }

    $existingByUsername = @{}
    foreach ($user in @($ExistingUsers)) {
        $username = ([string](Get-ObjectPropertyValue $user 'Username' '')).Trim().ToLowerInvariant()
        if ($username) { $existingByUsername[$username] = $user }
    }

    $plan = @()
    foreach ($item in @($UserPlan | Where-Object Action -ne 'Invalid')) {
        $existingUser = if ($existingByUsername.ContainsKey($item.Username)) { $existingByUsername[$item.Username] } else { $null }
        $profileConfigured = if ($null -ne $existingUser) {
            ConvertTo-BooleanValue (Get-ObjectPropertyValue $existingUser 'OutlookProfileConfigured' $false) $false
        } else { $false }

        $action = if ($profileConfigured) { 'AlreadyConfigured' } else { 'ManualSignInRequired' }
        $reason = if ($profileConfigured) {
            'Outlook profile is already configured for this user.'
        } else {
            'User must sign in to Outlook personally. The script never collects or stores the mailbox password.'
        }

        $plan += [pscustomobject]@{
            Username  = $item.Username
            FullName  = $item.FullName
            WorkEmail = $item.WorkEmail
            AppProfile = $item.AppProfile
            Action    = $action
            Reason    = $reason
        }
    }
    return $plan
}

function New-OutlookSignInChecklist {
    [CmdletBinding()]
    param(
        [object[]]$SignInPlan = @(),
        [Parameter(Mandatory)][string]$Path,
        [string]$ComputerName = ''
    )

    $directory = Split-Path -Parent $Path
    if ($directory -and -not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('# First Logon App Sign-In Checklist')
    $lines.Add('')
    if ($ComputerName) { $lines.Add("Computer: $ComputerName") }
    $lines.Add('Passwords and MFA codes must be entered by the account owner only. Do not write them in this file.')
    $lines.Add('')

    foreach ($item in @($SignInPlan)) {
        $lines.Add("## $($item.FullName) ($($item.Username))")
        $lines.Add('')
        if ($item.WorkEmail) { $lines.Add("Work email: $($item.WorkEmail)") }
        $lines.Add("Outlook status: $($item.Action)")
        $lines.Add('')
        $lines.Add('- [ ] Sign in to the local Windows account and change the temporary password if prompted.')
        $lines.Add('- [ ] Open Outlook and sign in personally, including MFA.')
        $lines.Add('- [ ] Wait for the mailbox to load, then send and receive a test email.')
        $lines.Add('- [ ] Check shared mailboxes, calendar, signature and default From address.')
        $lines.Add('- [ ] Open Google Drive for Desktop and sign in personally if Drive is required.')
        $lines.Add('- [ ] Open Chrome and sign in only if browser sync is approved.')
        $lines.Add('- [ ] Open Teams and confirm the correct work account is signed in.')
        $lines.Add('- [ ] Confirm Chrome, Drive, Outlook, Teams, Zoom and PDF files open correctly.')
        $lines.Add('')
    }

    $lines | Set-Content -LiteralPath $Path -Encoding UTF8
}


Export-ModuleMember -Function @(
    'ConvertTo-SafeUsername',
    'Read-ProvisioningConfig',
    'Read-ProvisioningRequests',
    'Read-MockState',
    'Get-ProvisioningPlan',
    'Write-ProvisioningLog',
    'Export-ProvisioningPlan',
    'Add-JournalEntry',
    'Read-ProvisioningJournal',
    'Get-RollbackPlan',
    'Get-AppProvisioningPlan',
    'Export-AppProvisioningPlan',
    'Get-OutlookSignInPlan',
    'New-OutlookSignInChecklist'
)

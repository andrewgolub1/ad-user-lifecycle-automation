<#
.SYNOPSIS
.DESCRIPTION
#>

param (
    [ValidateSet("Mock", "LiveAD")]
    [string]$Mode = "Mock",
    [string]$CsvPath = ".\output\validated_requests.csv",
    [string]$MockDbPath = ".\output\mock_ad_database.json",
    [string]$LogFile = ".\output\lifecycle_audit.log",
    [string]$Domain = "corp.local",
    [string]$BaseUsersOU = "OU=Corp_Users,DC=corp,DC=local",
    [string]$DisabledOU = "OU=Disabled_Users,DC=corp,DC=local"
)

$DepartmentGroupMap = @{
    "IT" = "GRP_IT_Admins"
    "HR" = "GRP_HR_Access"
    "Finance" = "GRP_Finance_Access"
    "Sales" = "GRP_Sales_Access"
}

function Write-AuditLog {
    param ([string]$Level, [string]$Message)
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $entry = "[$timestamp] [$Level] [$Mode] $Message"
    Add-Content -Path $LogFile -Value $entry -Encoding UTF8
    Write-Host $entry
}

function New-TempPassword {
    $upper = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".ToCharArray() | Get-Random -Count 3
    $lower = "abcdefghijklmnopqrstuvwxyz".ToCharArray() | Get-Random -Count 4
    $digits = "23456789".ToCharArray() | Get-Random -Count 3
    $special = "!@#$%&*".ToCharArray() | Get-Random -Count 2
    return -join (($upper + $lower + $digits + $special) | Sort-Object {Get-Random})
}

$outDir = Split-Path -Parent $LogFile
if ($outDir -and -not (Test-Path $outDir)) {
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
}

if ($Mode -eq "LiveAD") {
    Import-Module ActiveDirectory -ErrorAction Stop
}
else {
    if (-not (Test-Path $MockDbPath)) {
        $initDb = [PSCustomObject]@{ domain = $Domain; users = @()}
        $initDb | ConvertTo-Json -Depth 5 | Set-Content -Path $MockDbPath -Encoding UTF8
    }
    $MockDb = Get-Content -Path $MockDbPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($null -eq $MockDb.users) { $MockDb.users = @() }
}

$Requests = Import-Csv -Path $CsvPath
$Stats = @{ Onboarded = 0; Offboarded = 0; Warnings = 0 }

foreach ($User in $Requests) {
    $sam = $User.SamAccountName
    $dept = $User.Department
    $fullName = "$($User.FirstName) $($User.LastName)"
    $targetOU = "OU=$dept,$BaseUsersOU"
    $dateStr = Get-Date -Format "yyyy-MM-dd"

    if ($User.Action -eq "Onboard") {
        $tempPass = New-TempPassword
        $upn = "$sam@$Domain"
        $rbacGroups = @("GRP_All_Employees")
        if ($DepartmentGroupMap.ContainsKey($dept)) {
            $rbacGroups += $DepartmentGroupMap[$dept]
        }
        
        if ($Mode -eq "Mock") {
            $existing = $MockDb.users | Where-Object { $_.SamAccountName -eq $sam}
            if ($existing){
                Write-AuditLog -Level "WARN" -Message "User '$sam' already exists in Mock AD. Skipping."
                $Stats.Warnings++
                continue
            }

            $newUserObj = [PSCustomObject]@{
                Name = $fullName
                SamAccountName = $sam
                UserPrincipalName = $upn
                Department = $dept
                Title = $User.Title
                DistinguishedName = "CN=$fullName,$targetOU"
                Enabled = $true
                ChangePasswordAtLogon = $true
                MemberOf = @("Domain Users") + $rbacGroups
                Description = "Onboarded on $dateStr via automation"
            }
            $MockDb.users = @($MockDb.users) + $newUserObj
        }
        else {
            $existing = Get-ADUser -Filter "SamAccountName -eq '$sam'" -ErrorAction SilentlyContinue
            if ($existing) {
                Write-AuditLog -Level "WARN" -Message "User '$sam' already exists in AD. Skipping"
                $Stats.Warnings++
                continue
            }

            $securePass = ConvertTo-SecureString $tempPass -AsPlainText -Force
            New-ADUser -Name $fullName -GivenName $User.FirstName -Surname $User.LastName `
                -SamAccountName $sam -UserPrincipalName $upn -Department $dept -Title $User.Title `
                -Path $targetOU -AccountPassword $securePass -ChangePasswordAtLogon $true -Enabled $true
            
            foreach ($grp in $rbacGroups) {
                Add-ADGroupMember -Identity $grp -Members $sam
            }
        }

        Write-AuditLog -Level "INFO" -Message "ONBOARDED: $sam ($upn) | OU: $targetOU | Groups: $($rbacGroups -join ', ') | TempPass: $tempPass"
        $Stats.Onboarded++

    }

    elseif ($User.Action -eq "Offboard") {
        if ($Mode -eq "Mock") {
            $adUser = $MockDb.users | Where-Object { $_.SamAccountName -eq $sam}
            if (-not $adUser) {
                Write-AuditLog -Level "WARN" -Message "User '$sam' not found in Mock AD for offboarding"
                $Stats.Warnings++
                continue
            }

            $adUser.Enabled = $false
            $adUser.MemberOf = @("Domain Users")
            $adUser.DistinguishedName = "CN=$($adUser.Name), $DisabledOU"
            $adUser.Description = "Offboarded on $dateStr via automation"
        }
        else {
            $adUser = Get-ADUser -Filter "SamAccountName -eq '$sam'" -ErrorAction SilentlyContinue
            if (-not $adUser) {
                Write-AuditLog -Level "WARN" -Message "User '$sam' not found in AD for offboarding"
                Stats.Warnings++
                continue
            }

            Disable-ADAccount -Identity $sam
            $groups = Get-ADPrincipalGroupMembership -Identity $sam | Where-Object { $_.Name -ne "Domain Users" }
            foreach ($grp in $groups){
                Remove-ADGroupMember -Identity $grp -Members $sam -Confirm:$false
            }
            Set-ADUser -Identity $sam -Description "Offboarded on $dateStr via automation"
            Move-ADObject -Identity $adUser.DistinguishedName -TargetPath $DisabledOU
        }

        Write-AuditLog -Level "INFO" -Message "OFFBOARDED: $sam | Account disabled, RBAC groups revoked, moved to $DisabledOU"
        $Stats.Offboarded++

    }
}

if ($Mode -eq "Mock"){
    $MockDb | ConvertTo-Json -Depth 5 | Set-Content -Path $MockDbPath -Encoding UTF8
}

Write-Host "`n--- Execution Summary ---"
Write-Host "Onboarded : $($Stats.Onboarded)"
Write-Host "Offboarded: $($Stats.Offboarded)"
Write-Host "Warnings : $($Stats.Warnings)"
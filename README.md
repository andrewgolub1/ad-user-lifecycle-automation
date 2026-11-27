Automated Active Directory User Lifecycle Pipeline

## Overview
An end-to-end Identity and Access Management (IAM) automation pipeline built with **Python** and **PowerShell** to streamline L1/L2 Service Desk onboarding and offboarding workflows. The solution validates raw HR CSV exports, enforces Role-Based Access Control (RBAC) group assignments, generates secure temporary credentials, and maintains a compliance-ready audit trail.

To enable safe, server-less testing and CI validation without risking a production domain controller, the PowerShell provisioning engine includes a built-in **Mock Directory Simulator** (`-Mode Mock`) alongside production Active Directory cmdlets (`-Mode LiveAD`).

## Key Features
* **Pre-Provisioning Data Validation (Python):** Sanitizes user attributes, generates standardized `SamAccountName` logins (`f.lastname`, max 20 chars), blocks duplicate requests, and separates invalid rows into `rejected_requests.csv` for HR review.
* **Automated Onboarding & RBAC (PowerShell):** Provisions domain accounts into department-specific Organizational Units (`OU=Corp_Users`), assigns baseline (`GRP_All_Employees`) and role-based security groups, and enforces password reset at first logon.
* **Compliant Offboarding:** Immediately disables accounts, revokes all RBAC security group memberships, stamps offboarding metadata in the `Description` attribute (GDPR / ISO 27001 alignment), and moves objects to `OU=Disabled_Users`.
* **Dual Execution Modes & Audit Logging:** Supports local JSON state simulation (`Mock`) and live domain execution (`LiveAD`), recording timestamped events to `lifecycle_audit.log`.

## Project Structure
```text
ad-user-lifecycle-automation/
├── data/
│   └── hr_requests.csv            # Sample HR input containing valid and malformed records
├── src/
│   ├── hr_validator.py            # Stage 1: Python CSV sanitizer & validator
│   └── Invoke-ADLifecycle.ps1     # Stage 2: PowerShell AD provisioning & offboarding engine
├── output/
│   ├── validated_requests.csv     # Clean records ready for provisioning
│   ├── rejected_requests.csv      # Quarantined records with error reasons
│   ├── mock_ad_database.json      # Simulated Active Directory state store
│   └── lifecycle_audit.log        # Timestamped operational audit log
└── README.md
```

## Usage

### 1. Validate HR Requests (Python)
Run the validator from the repository root to sanitize `data/hr_requests.csv`:
```bash
python src/hr_validator.py
```

### 2. Provision & Offboard Accounts (PowerShell)
Execute the lifecycle script in **Mock** mode (local JSON simulation) or **LiveAD** mode (on a domain-joined machine with RSAT / ActiveDirectory module):
```powershell
# Local simulation mode (default)
powershell -ExecutionPolicy Bypass -File .\src\Invoke-ADLifecycle.ps1 -Mode Mock

# Production Active Directory mode
powershell -ExecutionPolicy Bypass -File .\src\Invoke-ADLifecycle.ps1 -Mode LiveAD
```

## Sample Execution Output
```text
[2026-11-27 15:37:26] [INFO] [Mock] ONBOARDED: j.kowalski (j.kowalski@corp.local) | OU: OU=Finance,OU=Corp_Users,DC=corp,DC=local | Groups: GRP_All_Employees, GRP_Finance_Access
[2026-11-27 15:37:26] [INFO] [Mock] ONBOARDED: a.nowak (a.nowak@corp.local) | OU: OU=HR,OU=Corp_Users,DC=corp,DC=local | Groups: GRP_All_Employees, GRP_HR_Access
[2026-11-27 15:37:26] [INFO] [Mock] ONBOARDED: p.zielinski (p.zielinski@corp.local) | OU: OU=IT,OU=Corp_Users,DC=corp,DC=local | Groups: GRP_All_Employees, GRP_IT_Admins
[2026-11-27 15:37:26] [INFO] [Mock] OFFBOARDED: j.kowalski | Account disabled, RBAC groups revoked, moved to OU=Disabled_Users,DC=corp,DC=local
[2026-11-27 15:37:26] [WARN] [Mock] User 't.wojcik' not found in Mock AD for offboarding

--- Execution Summary ---
Onboarded : 3
Offboarded: 1
Warnings  : 1
```

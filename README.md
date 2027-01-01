# PowerShell RMM Components

PowerShell scripts I use to build components for Datto RMM, which runs them on Windows endpoints. Each one handles a specific support, provisioning, or maintenance task.

Most folders keep the original script next to the improved version, with a review that explains what changed and why.

## Components

### Provisioning

| Component | What it does | Current script |
|---|---|---|
| [Remove-EntraDeviceJoin](Remove-EntraDeviceJoin/) | Removes a device's Microsoft Entra join before it joins a Windows domain, then confirms it left. | [Remove-EntraDeviceJoin.ps1](Remove-EntraDeviceJoin/Remove-EntraDeviceJoin.ps1) |
| [Disable-PersonalizedAds](Disable-PersonalizedAds/) | Turns off personalized ads and Settings app promos on a new PC before the first user signs in. | [Disable-PersonalizedAds.ps1](Disable-PersonalizedAds/Disable-PersonalizedAds.ps1) |
| [Set-PowerPlan](Set-PowerPlan/) | Sets display and sleep timeouts for plugged-in and battery power. | [Set-PowerPlan-Variables.ps1](Set-PowerPlan/Set-PowerPlan-Variables.ps1) |

### Maintenance and Repair

| Component | What it does | Current script |
|---|---|---|
| [Invoke-EndpointMaintenance](Invoke-EndpointMaintenance/) | Checks disk space, drive health, uptime, and pending restarts, and removes old system temp files. Repair and drive optimization are optional. | [Invoke-EndpointMaintenance II.ps1](Invoke-EndpointMaintenance/Invoke-EndpointMaintenance%20II.ps1) |
| [Run-DISM+SFC](Run-DISM%2BSFC/) | Repairs Windows with DISM and SFC, logs the results, and reports when a restart is needed. | [Invoke-HealthCheck.ps1](Run-DISM%2BSFC/Invoke-HealthCheck.ps1) |
| [New-RestorePoint](New-RestorePoint/) | Creates a System Restore point before a risky change and confirms it exists. | [Create-RestorePoint.ps1](New-RestorePoint/Create-RestorePoint.ps1) |
| [User Profile Cleanup](User%20Profile%20Cleanup/) | Removes one Windows user profile, including its registry entry and folder. A separate read-only script checks its size first. | [User Profile Cleanup_New.ps1](User%20Profile%20Cleanup/User%20Profile%20Cleanup_New.ps1) |

### Software Installation

| Component | What it does | Current script |
|---|---|---|
| [Local EXE Installer](Software%20Installations/Local%20EXE%20Installer/) | Reusable template that silently installs an `.exe` attached to the component, then checks that the app is installed. | [Local-Exe-Installer.ps1](Software%20Installations/Local%20EXE%20Installer/Local-Exe-Installer.ps1) |
| [Logitech Unifying Software](Software%20Installations/Logitech%20Unifying%20Software%20Install/) | Downloads the installer, checks its digital signature, and installs it silently. Includes an uninstall script. | [Install-LogitechUnifying_New.ps1](Software%20Installations/Logitech%20Unifying%20Software%20Install/Install-LogitechUnifying_New.ps1) |

## Current Status

| Component | Review | Logic checks (simulated) |
|---|---|---|
| Remove-EntraDeviceJoin | Complete | Complete |
| Disable-PersonalizedAds | Complete | Complete |
| Invoke-EndpointMaintenance | Complete | Complete |
| Run-DISM+SFC | Complete | Not recorded |
| New-RestorePoint | Complete | Not recorded |
| User Profile Cleanup | Complete | Not recorded |
| Set-PowerPlan | Fixed-value version reviewed, variables version pending | Not recorded |
| Local EXE Installer | 5 of 7 sections reviewed | Not recorded |
| Logitech Unifying Software | First review complete, second pending | Not recorded |

Logic checks use stand-ins for Windows tools, so they don't prove how a script behaves on a real endpoint. **Windows VM test results haven't been recorded for these versions yet.** I'll add them to each component as they're completed.

## Shared Conventions

These are the standards I work toward. Each component's README covers its own requirements, exit codes, and limitations.

- **Target:** Windows 10 and 11 workstations. Not every script checks for Windows Server, so choose targets carefully.
- **Runtime:** Windows PowerShell 5.1, running as SYSTEM through the RMM agent.
- **Clear results:** exit code `0` means success. Anything else means the job failed or needs attention, and the output says why.
- **Check the outcome:** where possible, a script confirms the result instead of assuming it worked because there was no error.
- **Small footprint:** no scheduled tasks or services are left behind. Some components keep a log or a backup on the endpoint.

## How I Build and Review Scripts

I use AI tools to draft and review scripts, and I decide what changes. The process has developed over time, so older components may not have gone through every step.

1. **Draft.** Most scripts start as a draft from Claude. Some began as my own, and a few early ones came from other AI tools.
2. **Review.** Usually a different AI model explains the script and points out what could go wrong. I've used Microsoft Copilot, GitHub Copilot, and Google AI Mode.
3. **Verify.** Each finding is checked against how PowerShell, Windows, and the RMM actually behave. I accept it, correct it, or reject it, and record the reason.
4. **Lint.** Newer scripts are checked with PSScriptAnalyzer.
5. **Test.** Scripts should be tested in an isolated Windows VM before production use.

The findings and decisions are in each component's `docs/` folder.

## Repository Structure

```
PowerShell-RMM-Components/
├── README.md
├── <Component>/
│   ├── README.md       ← what it does, setup, exit codes, limitations
│   ├── <Script>.ps1    ← current version, usually with the original beside it
│   └── docs/           ← review findings and decisions
└── Software Installations/
    ├── README.md
    └── <Component>/    ← same layout as above
```

## Using a Component

1. Read the component's README to see which script to use and what it changes.
2. Create a PowerShell component in the RMM and paste in the script.
3. Add any variables or files the README lists.
4. Run it on a test device before deploying it.

## Disclaimer

These scripts are examples of my work. Review and test them in your own environment before using them in production.

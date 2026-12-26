# Set-PowerPlan

A PowerShell script that sets the display and sleep timeouts on a Windows endpoint, for both plugged-in and battery power. Built to run as a Datto RMM component. The timeouts can be entered as component variables before each run, so the script doesn't need editing.

## Script Versions

The folder keeps all three versions to show how the script developed.

| Script | Timeouts | What it adds |
|---|---|---|
| [Set-PowerPlan_Original.ps1](Set-PowerPlan_Original.ps1) | Fixed in the script | My starting point: four `powercfg` commands. It reports success even if one fails. |
| [Set-PowerPlan_NewVersion1.ps1](Set-PowerPlan_NewVersion1.ps1) | Fixed in the script | Checks each command, and exits 1 if one fails. |
| [Set-PowerPlan-Variables.ps1](Set-PowerPlan-Variables.ps1) | Entered in the RMM | Keeps the error check, reads the timeouts from component variables, and validates them before changing anything. |

**Which one to use:** `Set-PowerPlan-Variables.ps1` if the timeouts vary by device or site, or `Set-PowerPlan_NewVersion1.ps1` if every endpoint gets the same values. The original is kept for reference only.

## Requirements

- Windows 10 or 11 workstation
- Windows PowerShell 5.1
- Runs as SYSTEM (the default for RMM components)

## Usage as an RMM Component

1. Create a new PowerShell component in the RMM and paste in `Set-PowerPlan-Variables.ps1`.
2. Add the four **String** input variables below. The names must match exactly.
3. Run the component against the endpoint, changing any values you need to.
4. Check the job output and exit code to confirm the settings were applied.

### Variables

| Variable | Suggested default | Controls |
|---|---|---|
| `MonitorTimeoutAC` | `120` | Display off, plugged in |
| `StandbyTimeoutAC` | `240` | Sleep, plugged in |
| `MonitorTimeoutDC` | `45` | Display off, on battery |
| `StandbyTimeoutDC` | `60` | Sleep, on battery |

- **Whole minutes from 0 to 1440** (24 hours). `0` means never.
- **All four are required.** The script has no built-in defaults, so set them on the component.
- If any value is blank or invalid, the script names the variable and stops without changing anything.

The suggested defaults are the values used in the two fixed versions.

### Example Output

```
monitor-timeout-ac = 120 minutes
standby-timeout-ac = 240 minutes
monitor-timeout-dc = 45 minutes
standby-timeout-dc = 60 minutes
Power settings applied successfully
```

## Exit Codes

These apply to `Set-PowerPlan-Variables.ps1`. `Set-PowerPlan_NewVersion1.ps1` uses the same codes but has no variables to validate.

| Code | Meaning |
|---|---|
| **0** | `powercfg` accepted all four settings. |
| **1** | Failed: a variable was blank or invalid (nothing was changed), or `powercfg` returned an error. Check the output for the cause. |

If `powercfg` fails partway through, the settings applied before the failure stay in place.

## Key Design Decisions

- **Failures are reported.** `powercfg` is an external program, so PowerShell keeps going when it returns an error. The script checks `$LASTEXITCODE` after each command, so a failed setting doesn't show as a successful job.
- **Input is checked first.** RMM variables arrive as text. All four are validated before any setting changes, so a typo can't leave an endpoint partly configured.
- **Values are capped at 1440 minutes.** This helps catch a value entered in seconds, such as `7200`.
- **Kept small.** Hardware detection and special handling for Modern Standby were considered and left out. The reasoning is in the review.

## Limitations

- **Values aren't read back.** Exit code 0 means `powercfg` accepted the settings. Group Policy, Intune, or vendor power tools can still override them.
- **Active power plan only.** If the device switches plans, the timeouts don't carry over.
- **Sleep depends on the hardware.** Run `powercfg /a` to see which sleep states a device supports.
- **Sleeping endpoints may be offline in the RMM.** Check the sleep timeouts against overnight patching and maintenance windows.
- **No server check.** The script doesn't exit on Windows Server, so target workstations only.

## Testing

*To be completed after VM and pilot testing.*

- [ ] Current power plan and timeouts are recorded before the first run, so they can be restored
- [ ] Valid values are applied and confirmed with `powercfg /query SCHEME_CURRENT` (exit 0)
- [ ] A blank variable is reported and nothing changes (exit 1)
- [ ] Invalid values (`60 min`, `1.5`, `-5`, `1441`) are reported and nothing changes (exit 1)
- [ ] A misspelled setting name in a test copy prints `Failed to set` (exit 1)
- [ ] RMM variables, job output, and exit codes work as expected

To test in a VM without the RMM, set the variables in an elevated PowerShell window first:

```powershell
$env:MonitorTimeoutAC = '120'
$env:StandbyTimeoutAC = '240'
$env:MonitorTimeoutDC = '45'
$env:StandbyTimeoutDC = '60'
powershell.exe -ExecutionPolicy Bypass -File .\Set-PowerPlan-Variables.ps1
$LASTEXITCODE
```

`powercfg /query` shows timeouts in seconds, in hexadecimal. For example, 120 minutes appears as `0x00001c20`.

## Development and Review

I wrote the original script, then improved it with an AI-assisted workflow, deciding on every change myself:

1. **Review.** Claude (Anthropic) reviewed the original, found that failures were reported as success, and drafted `Set-PowerPlan_NewVersion1.ps1`.
2. **Cross-model review.** Microsoft Copilot reviewed that version. Its suggestions were accepted or declined with documented reasoning.
3. **Extend.** Claude drafted `Set-PowerPlan-Variables.ps1` so the timeouts can be set in the RMM.

**Copilot review of the variables version:** _pending_

**VM test:** _pending_

The review of the first two versions is in [docs/Detailed-Review.md](docs/Detailed-Review.md).

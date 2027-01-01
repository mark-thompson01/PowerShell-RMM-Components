# Invoke-EndpointMaintenance

A PowerShell script that checks a Windows endpoint's health and removes old system temp files. It can also repair Windows with DISM and SFC, and optimize drive C, but only when asked. Built to run as a Datto RMM component.

> **Status:** Logic checks are complete. Testing on a Windows VM is pending.

## What It Does

| Step | When it runs | Changes the endpoint? |
|---|---|---|
| **Health check:** free space on C, drive health, uptime, pending restart | Every run | No |
| **Cleanup:** old files in `C:\Windows\Temp` | Every run | Yes |
| **Repair:** DISM, then SFC | Only if `Repair` is `true` | Yes |
| **Optimize:** drive C | Only if `Optimize` is `true` | Yes |

The health check flags:

- Less than 15% free space on C
- More than 14 days since the last restart
- Any drive Windows doesn't report as healthy
- A pending restart

### What It Doesn't Do

- **Restart the endpoint.** It reports when a restart is needed and leaves the timing to you.
- **Touch user profiles.** Nothing under `C:\Users` is deleted, including user temp folders.
- **Fix what the health check finds.** Low disk space or a failing drive is reported for someone to look at.

## Script Versions

| Script | Description |
|---|---|
| [Invoke-EndpointMaintenance II.ps1](Invoke-EndpointMaintenance%20II.ps1) | **Use this one.** Settings are checked first, failures are reported, and repair and optimization are opt-in. |
| [Invoke-EndpointMaintenance I.ps1](Invoke-EndpointMaintenance%20I.ps1) | The original, generated with Claude. Kept for reference only. It can report "No issues found" after a failure, and a negative file age can make it delete every temp file. |

## Requirements

- Windows 10 or 11 workstation
- Windows PowerShell 5.1
- Runs as SYSTEM (the default for RMM components) or as an elevated administrator
- For repairs, access to Windows Update or another repair source

## How It Works

```
Start
  │
  ├─ Start a log
  │     └─ Can't? ───────────────► Note it and continue
  │
  ├─ Invalid TempFileAgeDays? ───► Stop, exit 1
  │
  ├─ Check the endpoint's health
  │     └─ Can't read it? ───────► Stop, exit 1
  │
  ├─ Delete old temp files (in use or access denied? Skip and list them)
  │
  ├─ Repair = true? ─────────────► Run DISM, then SFC
  ├─ Optimize = true? ───────────► Optimize drive C
  │
  └─ Report
        ├─ Something failed ─────► exit 1
        ├─ Needs attention ──────► exit 2
        └─ Nothing to report ────► exit 0
```

Settings and health are checked before anything is deleted or repaired.

## Usage as an RMM Component

1. Create a new PowerShell component in the RMM and paste in `Invoke-EndpointMaintenance II.ps1`.
2. Add the variables you want from the table below.
3. Run it with `DryRun` set to `true` first to see what it would do.
4. Run it again with `DryRun` set to `false`.
5. Check the job output and exit code.

DISM and SFC can take a long time, so allow for that in the job timeout when `Repair` is on.

### Variables

All are optional. The names must match exactly.

| Variable | Type | Default | What it does |
|---|---|---|---|
| `TempFileAgeDays` | String | `7` | Deletes temp files older than this many days. Whole numbers from 1 to 365. |
| `Repair` | Boolean | `false` | Runs DISM and SFC |
| `Optimize` | Boolean | `false` | Optimizes drive C. Windows picks the right method for the drive, such as TRIM for an SSD. |
| `DryRun` | Boolean | `false` | Reports what would happen without deleting, repairing, or optimizing anything. It still writes a log. |

### Running It by Hand

Use an elevated PowerShell window. The same settings work as parameters:

```powershell
powershell.exe -ExecutionPolicy Bypass -File ".\Invoke-EndpointMaintenance II.ps1" -DryRun -Repair -Optimize
$LASTEXITCODE
```

Remove `-DryRun` to run it for real, and leave out `-Repair` or `-Optimize` to skip those steps.

### Example Output

The numbers below are made up.

A dry run with repair and optimization turned on:

```text
DRY RUN: nothing will be deleted, repaired, or optimized.
Health: C: 48.2% free, up 3 days, restart pending: False
DRY RUN: would delete 126 temp files older than 7 days.
DRY RUN: would run DISM and SFC.
DRY RUN: would optimize drive C.
Finished. No issues found.
```

A normal run on an endpoint that hasn't restarted in a while:

```text
Health: C: 48.2% free, up 20 days, restart pending: False
Cleanup: deleted 126 of 126 old temp files (312.4 MB).
[ATTENTION] Up for 20 days
```

## Exit Codes

| Code | Meaning | What to do |
|---|---|---|
| **0** | Finished, nothing to report | Nothing |
| **1** | Something failed | Read the `[FAILED]` lines |
| **2** | Finished, but the endpoint needs attention | Read the `[ATTENTION]` lines |

RMM tools usually show any non-zero code as a failed job, so a 2 may look like a failure even though the script finished. A dry run uses the same codes.

## Log Files

| Location | Contents |
|---|---|
| `C:\ProgramData\PCMaintenance\Maintenance_<timestamp>.log` | This script's log for each run. The 10 newest are kept. |
| `C:\Windows\Logs\DISM\dism.log` | DISM's own full log |
| `C:\Windows\Logs\CBS\CBS.log` | SFC's detailed results |

Logs include the computer name, the account that ran the script, and file paths. Check them before sharing.

## Key Design Decisions

- **Slow or disruptive steps are opt-in.** The original optimized the drive on every run.
- **`DryRun` instead of `-WhatIf`.** In a simulated run, the original's `-WhatIf` still optimized the drive. With `DryRun`, the script makes that decision itself.
- **Endpoint problems and script problems are separate.** A PC that needs a restart shouldn't look the same as a script that crashed.
- **Skipped files are listed.** Temp files are often in use, so skipping one is normal. Hiding it isn't.
- **Only the system temp folder is cleaned.** It's the same folder whether SYSTEM or an administrator runs the script.

## Limitations

- **SFC's results are matched in English.** On Windows in another language, a clean scan is reported as a failure.
- **Empty folders are left behind.** Only files are deleted.
- **No server check.** The script doesn't exit on Windows Server, so target workstations only.
- **Deleted files can't be restored.** They don't go to the Recycle Bin.

For a repair-only component with more detailed DISM and SFC reporting, see [Run-DISM+SFC](../Run-DISM%2BSFC/).

## Testing

Both versions were run through simulated failures with stand-ins for the Windows tools, and PSScriptAnalyzer reports no findings on the current version ([screenshot](docs/PSScriptAnalyzer%20Run%20II.png)). That doesn't prove how the script behaves on Windows.

**VM tests:** _pending_. The most important one confirms that the cleanup can't follow a redirected folder and delete files outside `C:\Windows\Temp`. The full list is in the [Detailed Review](docs/Detailed%20Review.md#windows-vm-tests).

## Development and Review

1. **Generate.** Claude (Anthropic) drafted the original.
2. **Lint.** PSScriptAnalyzer checked it and found nothing.
3. **Review.** GitHub Copilot explained it line by line, and I took notes and wrote down my questions.
4. **Analyze and rewrite.** I worked through the findings and questions with Claude, which drafted the new version.

The biggest lesson: "No issues found" only means something if the script can tell when a check failed. The original couldn't always do that.

All 10 findings, with before and after code and lessons learned, are in [docs/Detailed Review.md](docs/Detailed%20Review.md).

## Disclaimer

Test in a lab or on a pilot device before using this in production.

# Run DISM + SFC (System Health Check)

A Datto RMM component that runs Windows' built-in repair tools, `DISM /RestoreHealth` and `SFC /Scannow`, on an endpoint. It writes a timestamped log on the device, reports a clear pass or fail to Datto, and says when a reboot is needed to finish repairs.

> **Status:** Review complete. Testing on a Windows VM is pending.

## Files

| File | Description |
|------|-------------|
| `Run-DISM+SFC_Org.ps1` | The original script, as first drafted, before review |
| `Invoke-HealthCheck.ps1` | The finalized script, with every accepted review finding applied. **Use this one.** |
| [`docs/Detailed Review.md`](docs/Detailed%20Review.md) | Every finding, the reasoning, before and after code, and the test plan |

## What It Does

| Step | Tool | Purpose |
|------|------|---------|
| 1 | `DISM /Online /Cleanup-Image /RestoreHealth` | Checks and repairs the Windows component store, the source of clean files that SFC repairs from |
| 2 | `SFC /Scannow` | Checks protected system files and replaces damaged or missing ones from the component store |

DISM runs first on purpose. SFC can't repair anything if the component store it copies from is damaged.

## How It Works

```
Start
  │
  ├─ Clean up old logs (keep the 10 most recent)
  │
  ├─ Run DISM
  │     ├─ Exit 0 ─────────────► Success
  │     ├─ Exit 3010 ──────────► Success, reboot required
  │     └─ Anything else ──────► Failure, log hex code + likely cause
  │
  ├─ Run SFC, read its result message
  │     ├─ No violations ──────► Success
  │     ├─ Repaired ───────────► Success, reboot required
  │     ├─ Repair pending ─────► Failure, reboot and run again
  │     ├─ Couldn't repair ────► Failure, see CBS.log
  │     └─ Not recognized ─────► Use SFC's exit code
  │
  ├─ Reboot required? ── Yes ──► [ACTION] line, optionally flag a UDF
  │
  ├─ Either tool failed? ── Yes ──► FAILED, exit 1
  │
  └─ PASSED, exit 0
```

## Datto RMM Setup

1. **Create a new component** in Datto RMM with the script type *PowerShell*.
2. **Paste in** the contents of `Invoke-HealthCheck.ps1`.
3. **Change the log path.** Replace `CompanyName` in `$LogFolder` with your organization's folder name.
4. **Optional:** add the `RebootUDF` variable below.
5. **Run it on a test device** first. DISM and SFC together can take a long time, so allow for that when scheduling and setting job timeouts.

To run it by hand, use an elevated PowerShell window:

```powershell
powershell.exe -ExecutionPolicy Bypass -File .\Invoke-HealthCheck.ps1
```

## Component Variables

### Optional

Leave it blank (or don't add it) to keep the default behavior.

| Variable | Type | Example | Description |
|----------|------|---------|-------------|
| `RebootUDF` | String | `7` | Datto UDF number. When a reboot is needed, the script writes `Reboot required: Health check (<date>)` to it. A later run that doesn't need a reboot clears it, but only if this script wrote the value. |

Use a UDF number that isn't already used for something else. If it's shared with another component's reboot flag (such as the Local EXE Installer's), the health check never clears a value it didn't write.

## Expected Output

The end of a run where SFC found and repaired files:

```text
SFC result: Corrupt files were found and repaired. A reboot is recommended to finish replacing files.
SFC completed with exit code 1 (status: Repaired)
[PASSED] All health checks completed successfully.
[ACTION] Reboot this device to finish repairs.
Reboot flag written to UDF 7.

================ SUMMARY ================
Overall Result: PASSED
Reboot Required: Yes
DISM Exit Code: 0
SFC Exit Code: 1
SFC Status: Repaired
Log saved to: C:\ProgramData\CompanyName\Logs\Health_2026-12-26_22-30-00.log
=========================================
```

Every line also has a timestamp in front of it in the log file.

| Exit code | Meaning |
|-----------|---------|
| `0` | PASSED. Both tools succeeded, or repaired what they found. Check `Reboot Required` in the summary. |
| `1` | FAILED. DISM failed, SFC couldn't repair files, or SFC couldn't run because a reboot is pending. The log says which, and what to do next. |

The exit code is always `0` or `1` because Datto RMM treats any other non-zero code as a failed job. A reboot-required result is reported in the summary and the optional UDF instead.

## Log Files

| Location | Contents |
|----------|----------|
| `C:\ProgramData\CompanyName\Logs\Health_<timestamp>.log` | This script's log for each run. The 10 most recent are kept. |
| `C:\Windows\Logs\DISM\dism.log` | DISM's own full log |
| `C:\Windows\Logs\CBS\CBS.log` | SFC's detailed results, including which files it repaired or couldn't repair |

## Original vs. Final

The original script worked on a healthy machine, but the review found that it could report the wrong result in both directions, and that its log was hard to read. Here's what changed:

| Area | Original (`Run-DISM+SFC_Org.ps1`) | Final (`Invoke-HealthCheck.ps1`) |
|------|-----------------------------------|----------------------------------|
| Old logs | Kept forever | 10 most recent kept |
| DISM output | Written all at once after DISM finished, full of progress-bar lines | Streamed line by line, progress bars filtered out |
| DISM errors | Raw negative number (e.g. `-2146498529`) | Hex code (`0x800F081F`) plus a likely cause for common repair-source and WSUS errors |
| DISM exit code `3010` | FAILED | PASSED, reboot required |
| SFC output | Could be spaced-out text full of null characters | Readable, progress lines filtered out |
| SFC result | Based on its exit code, which isn't reliable | Based on SFC's own result message, with the exit code as a fallback |
| SFC repaired files | Could show FAILED | PASSED, reboot required |
| SFC blocked by a pending reboot | Could show PASSED, with no explanation | FAILED, with "reboot and run again" |
| Reboot needed | Not reported | `[ACTION]` line, `Reboot Required:` in the summary, optional Datto UDF |
| Length | 110 lines | 194 lines |

## Limitations

- **SFC's result messages are matched in English.** On non-English Windows, the script falls back to SFC's exit code and logs a warning saying so.
- **DISM needs a repair source.** By default that's Windows Update. Endpoints that can't reach it, or that use WSUS without repair content, will fail DISM. The log identifies these errors, but fixing them means a network or Group Policy change (see Finding 4.2 in the review).
- **It never reboots the device.** It reports that a reboot is needed and leaves the timing to you.
- **SFC restores Microsoft's original system files.** Anything that relies on modified system files will have those changes undone.
- **The UDF needs the Datto agent.** On a device without it, the UDF update is skipped with a warning and the result isn't affected.

## Development and Review

The original script was drafted with Claude. I've used Microsoft Copilot to review earlier components, so for this one I reviewed it section by section with **Google AI Mode** to get hands-on experience using a different model for the same job. I checked each finding against how the script actually runs (unattended, as SYSTEM, through Datto RMM) before deciding whether to change it.

The review produced eight findings across four sections, all accepted. The most important:

- **Results can't be wrong in either direction anymore.** A repaired machine no longer shows FAILED, and a machine SFC never checked no longer shows PASSED.
- **The log is readable.** No progress-bar noise or garbled SFC output.
- **Reboots are reported.** In every summary, and optionally in a Datto UDF you can filter on.

Every finding, the reasoning, before and after code, and the test plan are in [Detailed Review.md](docs/Detailed%20Review.md).

## Disclaimer

Test in a lab or on a pilot device before using this in production.

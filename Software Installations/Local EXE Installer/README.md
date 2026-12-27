# Local EXE Installer

A Datto RMM component template that silently installs an application from an `.exe` you upload to the component. Set a few component variables, attach the installer, and deploy. The script handles detection, installation, exit codes, verification, and logging.

Use this when you **already have the installer file**. For installers downloaded from a vendor URL at runtime, see the Remote Download Installer in this repo.

## Features

- **Skips devices that already have the app**, by registry DisplayName or by file path
- **Optional minimum version**, so the same component can push updates over older installs
- **Verifies the install actually worked**: a "successful" install that can't be detected fails the job instead of showing a green checkmark
- **Handles reboot-required installs** (exit codes `3010` / `1641`) without failing the job, and can flag them in a Datto UDF
- **Logs to the console and to disk**: readable output in Datto's StdOut/StdErr panes, plus a persistent log on the device
- **Shows the installer's own log on failure**, so you don't have to remote in to see what went wrong
- **Runs locally for testing** with fallback values, no Datto required

## How It Works

```
Start
  │
  ├─ Already installed (and meets MinimumVersion)? ──► Skip, exit 0
  │
  ├─ Installer file missing? ──────────────────────► Fail, exit 1
  │
  ├─ Run installer silently and wait
  │     ├─ Exit 0 ─────────────► Success
  │     ├─ Exit 3010 / 1641 ───► Success, reboot required
  │     └─ Anything else ──────► Fail, show installer log, exit with that code
  │
  ├─ App detected after install? ── No ──► Fail, exit 1
  │
  ├─ Reboot required? ── Yes ──► Warn, optionally write to UDF
  │
  └─ Done, exit 0
```

## Datto RMM Setup

1. **Create a new component** in Datto RMM: category *Applications*, script type *PowerShell*.
2. **Paste in** the contents of `Local-ExeInstaller.ps1`.
3. **Attach the installer `.exe`** to the component. Datto downloads it to the same folder as the script when the job runs.
4. **Add the component variables** below (Component → Variables, type *String*).
5. **Run it against a test device** first, then deploy.

## Component Variables

### Required

| Variable | Example | Description |
|----------|---------|-------------|
| `AppName` | `7-Zip*` | DisplayName as shown in Programs and Features. Wildcards allowed; keep it specific enough to match only the intended app. |
| `InstallerFile` | `7z2408-x64.exe` | File name of the `.exe` attached to the component. |
| `InstallArgs` | `/S` | Silent install switches for this installer. Use `{LogFile}` where the installer accepts a log path. |

### Optional

Leave these blank (or don't add them) to keep the default behavior.

| Variable | Example | Description |
|----------|---------|-------------|
| `MinimumVersion` | `24.08` | Install over older versions instead of skipping. The job fails if the version is still too old afterward. Use it when pushing updates. |
| `DetectionPath` | `%ProgramFiles%\7-Zip\7z.exe` | Detect the app by a file instead of the registry. Use it for apps that don't appear in Programs and Features. Environment variables are expanded. |
| `RebootUDF` | `5` | Datto UDF number. If a reboot is required, the script writes `Reboot required: <AppName> (<date>)` to it. |

## Examples

**7-Zip (NSIS installer):**

| Variable | Value |
|----------|-------|
| `AppName` | `7-Zip*` |
| `InstallerFile` | `7z2408-x64.exe` |
| `InstallArgs` | `/S` |

**InstallShield-wrapped MSI, with a verbose install log:**

| Variable | Value |
|----------|-------|
| `AppName` | `Your App Name` |
| `InstallerFile` | `YourApp-Setup.exe` |
| `InstallArgs` | `/S /v"/qn ALLUSERS=1 REBOOT=ReallySuppress /L*v {LogFile}"` |

`/S` silences the InstallShield wrapper, and `/v"..."` passes the rest to the MSI inside it.

> **Finding silent switches:** They vary by installer type. Check the vendor's deployment docs first. Common ones are `/S` (NSIS), `/VERYSILENT /NORESTART` (Inno Setup), and `/S /v"/qn"` (InstallShield). Running the installer with `/?` sometimes lists them.

## Exit Codes

| Code | Meaning | Datto result |
|------|---------|--------------|
| `0` | Installed and verified, or already installed | ✅ Success |
| `0` + `REBOOT REQUIRED` in output | Installed, reboot needed to finish | ✅ Success (flagged in output / UDF) |
| `1` | Installer missing, bad config, launch failure, or app not detected after install | ❌ Failure |
| *Other* | Installer's own failure code, passed through | ❌ Failure |

## Logging

| Log | Location | Contents |
|-----|----------|----------|
| Console | Datto job output | INFO/WARN in StdOut, ERROR in StdErr |
| Script log | `C:\Windows\Temp\<AppName>-Script.log` | Everything the script did, timestamped |
| Installer log | `C:\Windows\Temp\<AppName>-Install.log` | The installer's own log (only if `{LogFile}` is used in `InstallArgs`) |

Sample output:

```
[2026-12-26 18:00:01] [INFO] ===== Local EXE Installer started =====
[2026-12-26 18:00:01] [INFO] App: 7-Zip* | Installer: 7z2408-x64.exe | Running as: SYSTEM on WS-0142
[2026-12-26 18:00:01] [INFO] Detection method: registry Uninstall keys (DisplayName -like '7-Zip*')
[2026-12-26 18:00:01] [INFO] 7-Zip* not found.
[2026-12-26 18:00:01] [INFO] Installing 7-Zip*...
[2026-12-26 18:00:04] [INFO] Installer finished successfully (exit code 0).
[2026-12-26 18:00:04] [INFO] Verified: 7-Zip* is installed (7-Zip 24.08 (x64), version 24.08).
[2026-12-26 18:00:04] [INFO] ===== Local EXE Installer finished =====
```

## Testing Locally

The script runs outside Datto using its fallback values, or you can set the variables yourself:

```powershell
$env:AppName       = "7-Zip*"
$env:InstallerFile = "7z2408-x64.exe"
$env:InstallArgs   = "/S"
.\Local-ExeInstaller.ps1
```

Put the installer in the same folder as the script. To match how Datto runs it, test as SYSTEM:

```powershell
psexec -s -i powershell.exe
```

## Requirements

- Windows PowerShell 5.1 or later
- Administrator or SYSTEM rights (Datto RMM components run as SYSTEM by default)
- Datto RMM, for component variables and UDFs (the script also runs standalone)

## Review & Validation

This script was built with an AI-assisted workflow: drafted with Claude, reviewed section by section with GitHub Copilot (Section 1 first with Google AI Mode), with every finding checked against how the script actually runs in Datto RMM before any change was made, then tested in an isolated Windows VM.

The full review, with each finding, the analysis, and before/after code, is in [Detailed Review.md](Detailed%20Review.md).

## Disclaimer

Test in a lab or on a pilot group before deploying broadly. Installers behave differently, and silent switches, exit codes, and detection all vary by vendor.

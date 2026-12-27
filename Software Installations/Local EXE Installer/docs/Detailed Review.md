# Detailed Review: Local-ExeInstaller.ps1

A section-by-section review of `Local-ExeInstaller.ps1`, a Datto RMM component template that silently installs an application from a local `.exe` attached to the component.

## Review Method

This script was built using an AI-assisted workflow with human validation at every step:

1. **Generate:** Initial script drafted with Claude (Anthropic), based on a production Mitel Connect install component and generalized into a reusable template.
2. **Review:** Each section reviewed independently with **GitHub Copilot** to check logic, PowerShell best practices, and edge cases. (Section 1 was first reviewed with Google AI Mode before switching to Copilot for the rest of the review.)
3. **Analyze:** Every reviewer finding is evaluated against how the script actually runs in Datto RMM (SYSTEM context, component package folder) before deciding whether a change is needed.
4. **Change:** Accepted findings are applied to the script and documented below with before/after code.
5. **Test:** Script tested in an isolated Windows VM before publishing.

AI reviewers can be wrong or miss context, so each finding records what the reviewer said, whether it applies in practice, and what (if anything) changed.

## Section Index

| # | Section | Status |
|---|---------|--------|
| 1 | Configuration & File Paths | ✅ Reviewed, changed |
| 2 | Logging (`Write-Log`) | ⏳ Pending |
| 3 | Install Detection (`Get-InstalledApp`) | ✅ Reviewed, changed |
| 4 | Pre-Install Checks (already installed / installer present) | ✅ Reviewed, changed |
| 5 | Installer Execution (arguments, splatting, try/catch) | ⏳ Pending |
| 6 | Exit Code Handling | ✅ Reviewed, changed |
| 7 | Post-Install Verification & Finish | ✅ Reviewed, changed |

## Summary of Changes

| Section | Finding | Change |
|---------|---------|--------|
| 1 | Installer path depended on the current working directory | Resolve the installer from the script's own folder (`$PSScriptRoot`) |
| 3 | Registry read errors were hidden and looked like "not installed" | Capture errors, ignore expected ones, log the rest |
| 4 | "Already installed" check ignored version and accepted any wildcard match | Optional `MinimumVersion`, multiple-match warning, matched name logged |
| 6 | Reboot-required installs looked the same as normal successes | Reboot flag, clear warning, optional `RebootUDF` variable |
| 7 | Job reported success even when the app wasn't detected | Missing detection now fails the job; optional `DetectionPath` variable |

---

## Section 1: Configuration & File Paths

**Purpose:** Reads Datto RMM component variables (`$env:AppName`, `$env:InstallerFile`, `$env:InstallArgs`) with fallback values for local testing, builds a filesystem-safe name for the log files, and resolves the full path to the installer.

**Reviewer finding (Google AI Mode):** `$installer` was built from `$PWD` (the current working directory). If the script is run from a different directory than the one holding the `.exe`, for example from a console opened in `C:\Windows\System32`, the installer won't be found.

**Analysis:** In Datto RMM this doesn't happen. The agent downloads the component (script plus attached files) into a package folder on the device and runs the script with that folder as the working directory, so `$PWD` contains the installer. Running as SYSTEM doesn't affect `$PWD`; it only changes user-specific paths like `$env:USERPROFILE`, which is why logs are written to `$env:WINDIR\Temp`.

The finding *is* valid for manual runs, such as testing in a VM with a console open in a different folder than the script.

### Before

```powershell
$installer = Join-Path $PWD $installerFile
```

### After

```powershell
# Resolve the installer relative to the script's own folder. Under Datto this is the
# component package folder; locally it's wherever the .ps1 lives. Falls back to $PWD
# if the code is run as a command instead of a .ps1 file ($PSScriptRoot is empty then).
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { $PWD.Path }
$installer = Join-Path $scriptDir $installerFile
```

### What's changing

- **`$PWD` → `$PSScriptRoot`:** `$PWD` is wherever the console happens to be. `$PSScriptRoot` is always the folder the `.ps1` file lives in, which is where the installer sits next to it.
- **Fallback kept:** `$PSScriptRoot` is empty when code is run as a command rather than a script file, so `$PWD` is still used in that case.
- **Comment-based help updated** to describe the new behavior.

**Result:** The script finds the installer the same way under Datto RMM, in a test VM, and when run from any folder.

---

## Section 2: Logging (`Write-Log`)

*Pending review.*

---

## Section 3: Install Detection (`Get-InstalledApp`)

**Purpose:** Searches the 64-bit and 32-bit Uninstall registry keys for an entry whose DisplayName matches `AppName`.

**Reviewer finding (GitHub Copilot):** Registry lookup errors are hidden. `Get-InstalledApp` suppresses errors, so a registry read problem can look like "not installed." The script may then run the installer unnecessarily, or fail verification, without clearly identifying the lookup problem.

**Analysis:** Valid. `-ErrorAction SilentlyContinue` was there for a good reason: on 32-bit Windows the `WOW6432Node` path doesn't exist, and that error is expected noise. But it also hid *real* problems, like a permissions issue or a corrupt key. The fix is to keep ignoring the expected error and surface everything else.

### Before

```powershell
function Get-InstalledApp {
    param([string]$Name)
    $uninstallPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )
    Get-ItemProperty $uninstallPaths -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -like $Name }
}
```

### After

```powershell
function Get-InstalledApp {
    param([string]$Name)
    $uninstallPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )
    $regErrors = $null
    $entries = Get-ItemProperty $uninstallPaths -ErrorAction SilentlyContinue -ErrorVariable regErrors |
        Where-Object { $_.DisplayName -like $Name }

    # A missing path is expected (e.g. no WOW6432Node on 32-bit Windows). Anything else
    # is a real read problem, so keep it for the main script to report. (Not logged here,
    # because Write-Log output inside this function would mix into its return value.)
    $script:registryErrors = @($regErrors | Where-Object { $_.CategoryInfo.Category -ne 'ObjectNotFound' })

    $entries
}

function Write-RegistryErrors {
    foreach ($err in $script:registryErrors) {
        Write-Log "Registry read error during detection: $($err.Exception.Message)" -Level WARN
    }
}
```

`Write-RegistryErrors` is called right after both the pre-install and post-install detection. If verification fails and registry errors were logged, the script adds:

```powershell
if ($script:registryErrors.Count -gt 0) {
    Write-Log "Registry read errors were logged above, so the detection itself may have failed rather than the install." -Level ERROR
}
```

### What's changing

- **`-ErrorVariable regErrors`:** Errors are still kept off the console, but now they're captured instead of thrown away.
- **Expected errors filtered out:** "Path not found" (`ObjectNotFound`) is dropped, since a missing `WOW6432Node` key on 32-bit Windows is normal.
- **Real errors reported:** Anything else is logged as a WARN after each detection, and a failed verification points out that the *detection* may be the problem, not the install.
- **Logged outside the function on purpose:** `Write-Log` uses `Write-Output`, and in PowerShell anything a function outputs becomes part of its return value. Logging inside `Get-InstalledApp` would mix log lines into the registry results, so errors are stored in a script-scoped variable and logged by the main script instead.

**Result:** A registry problem is now visible in the job output instead of quietly looking like "not installed."

---

## Section 4: Pre-Install Checks

**Purpose:** Before installing, checks whether the app is already installed (skip if so) and whether the installer file exists (fail if not).

**Reviewer finding (GitHub Copilot):** The initial "already installed" check can skip an install incorrectly. It accepts any matching display name, including wildcard matches, without checking the version or whether it's the intended product. That can report success while leaving an outdated or different matching app in place.

**Analysis:** Valid on both counts. A wildcard like `Mitel*` could match a different Mitel product, and with no version check, a device running a two-year-old version gets skipped as "already installed." Both are realistic in an MSP environment where the component gets reused to push updates.

### Before

```powershell
# 1. Already installed?
$installed = Get-InstalledApp -Name $appName
if ($installed) {
    Write-Log "$appName already installed (version $($installed[0].DisplayVersion)). Skipping."
    exit 0
}
```

Any match, any version → skip. If several entries matched, the script silently used the first one.

### After

New optional variable in the Configuration section:

```powershell
$minimumVersion = $env:MinimumVersion
```

Validated at the start of the run, so a typo stops the job instead of being ignored:

```powershell
$minVersionObj = $null
if ($minimumVersion) {
    $minVersionObj = ConvertTo-Version $minimumVersion
    if (-not $minVersionObj) {
        Write-Log "MinimumVersion '$minimumVersion' isn't a valid version number (expected something like 24.08 or 1.2.3)." -Level ERROR
        exit 1
    }
    Write-Log "Minimum version required: $minVersionObj"
}
```

New helpers for reading and comparing versions:

```powershell
# Pulls a version number out of text like "24.08", "1.2.3.4" or "5.1 (x64)".
function ConvertTo-Version {
    param([string]$Text)
    if ($Text -match '\d+(\.\d+){0,3}') {
        $v = $Matches[0]
        if ($v -notmatch '\.') { $v += '.0' }   # [version] needs at least major.minor
        try { return [version]$v } catch { return $null }
    }
    return $null
}

# $true = meets MinimumVersion (or none set), $false = too old, $null = version unreadable
function Test-VersionOk {
    param($Found)
    if (-not $minVersionObj) { return $true }
    $installedVersion = ConvertTo-Version $Found.Version
    if (-not $installedVersion) { return $null }
    return ($installedVersion -ge $minVersionObj)
}
```

The pre-install check:

```powershell
# 1. Already installed?
$found = Test-AppInstalled
Write-RegistryErrors

if ($found) {
    if ($found.Count -gt 1) {
        Write-Log "$($found.Count) Uninstall entries match '$appName': $($found.AllNames). Using '$($found.Name)'. Make AppName more specific if this isn't the intended app." -Level WARN
    }

    $versionOk = Test-VersionOk $found
    if ($versionOk -eq $true) {
        Write-Log "$appName already installed ($($found.Name), version $($found.Version)). Skipping."
        exit 0
    }
    elseif ($versionOk -eq $false) {
        Write-Log "Installed version $($found.Version) is older than MinimumVersion $minVersionObj. Installing update..."
    }
    else {
        Write-Log "Found $($found.Name) but couldn't read its version ('$($found.Version)'), so it can't be confirmed against MinimumVersion $minVersionObj. Installing." -Level WARN
    }
}
else {
    Write-Log "$appName not found."
}
```

`Test-AppInstalled` now returns an object (matched name, version, number of matches, all matched names) instead of a text string, so the checks can make decisions on each piece. When `DetectionPath` is used, the version comes from the file's own version info.

### What's changing

- **New optional `MinimumVersion` variable:** If the installed version is older, the script installs over it instead of skipping. Leave it blank and the script behaves as before: any match is "installed."
- **Version comparison done properly:** Versions are compared as `[version]` objects, not text. As text, `"9.0"` sorts *after* `"10.0"`; as versions, 10.0 is correctly newer. `ConvertTo-Version` also handles messy DisplayVersion values like `5.1 (x64)`.
- **Unreadable versions handled safely:** If a version can't be read, the script logs a warning and installs rather than wrongly skipping.
- **Bad config fails fast:** An invalid `MinimumVersion` (e.g. a typo) stops the job with a clear error instead of being silently ignored.
- **Multiple matches flagged:** If `AppName` matches more than one entry, every match is listed in a WARN, so an overly broad wildcard is obvious in the job output.
- **Matched name logged:** The skip message now shows *which* entry matched, not just `AppName`, so you can see if it matched the wrong product.
- **Post-install check uses the same rules:** If `MinimumVersion` is set and the version is still too old after installing, the job fails (exit 1) because the upgrade didn't take.

**Result:** The script no longer skips outdated installs or quietly accepts the wrong product, and a vague `AppName` is called out in the output.

---

## Section 5: Installer Execution

*Pending review.*

---

## Section 6: Exit Code Handling

**Purpose:** Interprets the installer's exit code: `0` is success, `3010` and `1641` are success with a reboot required, and anything else is a failure (the script exits with that code and prints the last 20 lines of the installer log).

**Reviewer finding (GitHub Copilot):** The script returns `0` for installer exit codes `3010` and `1641`, so Datto may not distinguish reboot-required installs from ordinary successes.

**Analysis:** Valid concern, but passing `3010` through as the script's exit code isn't the right fix. Datto RMM treats any non-zero exit code as a failed job, so a successful install would show as a failure and trigger alerts for no reason. The better fix is to keep `exit 0` (the install *did* succeed) and make the reboot requirement visible another way.

### Before

```powershell
# 4. Interpret the exit code
$code = $proc.ExitCode
if ($code -eq 0) {
    Write-Log "Installer finished successfully (exit code 0)."
}
elseif ($code -in 3010, 1641) {
    Write-Log "Installer succeeded but a reboot is required (exit code $code)." -Level WARN
}
else {
    # ... failure handling ...
}

# ... verification ...

exit 0
```

The reboot warning was logged once, in the middle of the output, and nothing else happened. The job ended exactly like a normal success.

### After

```powershell
# 4. Interpret the exit code
$code = $proc.ExitCode
$rebootRequired = $false

if ($code -eq 0) {
    Write-Log "Installer finished successfully (exit code 0)."
}
elseif ($code -in 3010, 1641) {
    $rebootRequired = $true
    Write-Log "Installer succeeded but a reboot is required (exit code $code)." -Level WARN
}
else {
    # ... failure handling (unchanged) ...
}

# ... verification ...

# 6. Reboot handling - Datto treats any non-zero exit as a failure, so the job exits 0
#    and the reboot requirement is surfaced in the output (and optionally a UDF) instead.
if ($rebootRequired) {
    Write-Log "REBOOT REQUIRED to finish installing $appName." -Level WARN

    if ($rebootUdf) {
        if ($rebootUdf -match '^\d+$') {
            try {
                $udfValue = "Reboot required: $appName ($(Get-Date -Format 'yyyy-MM-dd'))"
                Set-ItemProperty -Path 'HKLM:\SOFTWARE\CentraStage' -Name "Custom$rebootUdf" -Value $udfValue -ErrorAction Stop
                Write-Log "Reboot flag written to UDF $rebootUdf."
            }
            catch {
                Write-Log "Could not write reboot flag to UDF $rebootUdf : $($_.Exception.Message)" -Level WARN
            }
        }
        else {
            Write-Log "RebootUDF '$rebootUdf' is not a number. Skipping UDF write." -Level WARN
        }
    }
}
```

New optional variable in the Configuration section:

```powershell
$rebootUdf = $env:RebootUDF
```

### What's changing

- **`$rebootRequired` flag:** The script now remembers that a reboot is needed instead of just mentioning it once. That lets it act on it later, after verification passes.
- **`REBOOT REQUIRED` warning at the end:** The reboot notice now appears near the bottom of the output, right before the script finishes, where it's hard to miss.
- **New optional `RebootUDF` variable:** Set it to a Datto UDF number (e.g. `5`) and the script writes `Reboot required: <AppName> (<date>)` to `HKLM:\SOFTWARE\CentraStage\Custom<n>`. Devices waiting for a reboot can then be filtered, reported on, or targeted by a reboot policy in Datto.
- **Safe by design:** The UDF number is checked to be numeric, and a failed UDF write only logs a warning. It never fails a job where the install itself succeeded.
- **Still `exit 0`:** The install succeeded, so the job stays green in Datto.

**Result:** Reboot-required installs still count as successful in Datto, but they no longer look the same as ordinary successes.

---

## Section 7: Post-Install Verification & Finish

**Purpose:** After a successful exit code, confirms the app is actually installed before reporting success.

**Reviewer finding (GitHub Copilot):** If the app is expected to create an Uninstall registry entry, a missing entry should be treated as a failure (non-zero exit). Otherwise Datto marks the job successful even though the install didn't take, which makes failures harder to spot. If the app legitimately doesn't register there, verify with a more appropriate signal, such as its executable or service.

**Analysis:** Agreed. Some installers return `0` even when the install fails or gets rolled back, and a warning buried in StdOut under a green checkmark is easy to miss across many devices. Failing the job outright is the safer default. Copilot's second point matters too: some apps (portable installs, some per-machine EXEs) never create an Uninstall entry, so a registry-only check would fail them falsely.

### Before

```powershell
# 1. Already installed?
$installed = Get-InstalledApp -Name $appName
if ($installed) {
    Write-Log "$appName already installed (version $($installed[0].DisplayVersion)). Skipping."
    exit 0
}

# ...

# 5. Verify
$installed = Get-InstalledApp -Name $appName
if ($installed) {
    Write-Log "Verified: $appName version $($installed[0].DisplayVersion) is installed."
}
else {
    Write-Log "Installer reported success, but no Uninstall entry matches '$appName'. Check that AppName matches the DisplayName exactly, or use a wildcard." -Level WARN
}

Write-Log "Script log: $scriptLog"
Write-Log "===== Local EXE Installer finished ====="
exit 0
```

If the app wasn't found, the script logged a **warning** and still finished with `exit 0`, so Datto showed the job as successful.

### After

New optional variable in the Configuration section:

```powershell
$detectionPath = if ($env:DetectionPath) { [Environment]::ExpandEnvironmentVariables($env:DetectionPath) } else { $null }
```

New helper function, so the pre-install and post-install checks use the same detection method. It returns an object describing what was found (or `$null`), which Section 4 also uses for version checks:

```powershell
# Returns an object describing what was detected, or $null if nothing was.
# Uses DetectionPath when set; otherwise the registry Uninstall keys.
function Test-AppInstalled {
    if ($detectionPath) {
        if (-not (Test-Path $detectionPath)) { return $null }
        $item    = Get-Item $detectionPath
        $verText = $null
        if ($item.VersionInfo) {
            $verText = if ($item.VersionInfo.FileVersion) { $item.VersionInfo.FileVersion } else { $item.VersionInfo.ProductVersion }
        }
        return [pscustomobject]@{
            Name     = $detectionPath
            Version  = if ($verText) { $verText } else { 'unknown' }
            Count    = 1
            AllNames = $detectionPath
        }
    }

    $entries = @(Get-InstalledApp -Name $appName)
    if ($entries.Count -eq 0) { return $null }
    return [pscustomobject]@{
        Name     = $entries[0].DisplayName
        Version  = if ($entries[0].DisplayVersion) { $entries[0].DisplayVersion } else { 'unknown' }
        Count    = $entries.Count
        AllNames = ($entries.DisplayName -join '; ')
    }
}
```

Logged at the start of every run:

```powershell
if ($detectionPath) { Write-Log "Detection method: file path ($detectionPath)" }
else                { Write-Log "Detection method: registry Uninstall keys (DisplayName -like '$appName')" }
```

The pre-install check also uses `Test-AppInstalled`; see Section 4 for its current code.

Post-install check:

```powershell
# 5. Verify - a "successful" install that can't be detected is treated as a failure
$found = Test-AppInstalled
Write-RegistryErrors

if (-not $found) {
    if ($detectionPath) {
        Write-Log "Installer exited with code $code, but $detectionPath does not exist. Treating as a failed install." -Level ERROR
    }
    else {
        Write-Log "Installer exited with code $code, but no Uninstall entry matches '$appName'. Treating as a failed install. If this app doesn't register in Programs and Features, set DetectionPath; otherwise check AppName against the exact DisplayName." -Level ERROR
        if ($script:registryErrors.Count -gt 0) {
            Write-Log "Registry read errors were logged above, so the detection itself may have failed rather than the install." -Level ERROR
        }
    }
    exit 1
}

$versionOk = Test-VersionOk $found
if ($versionOk -eq $false) {
    Write-Log "Installer exited with code $code, but the installed version is $($found.Version), still below MinimumVersion $minVersionObj. The install didn't upgrade the app." -Level ERROR
    exit 1
}
elseif ($null -eq $versionOk) {
    Write-Log "Couldn't read the installed version ('$($found.Version)') to confirm MinimumVersion $minVersionObj." -Level WARN
}

Write-Log "Verified: $appName is installed ($($found.Name), version $($found.Version))."
```

### What's changing

- **WARN + `exit 0` → ERROR + `exit 1`:** An install that can't be detected now fails the job in Datto instead of passing silently. The ERROR line goes to StdErr, so it shows in Datto's StdErr pane.
- **New optional `DetectionPath` variable:** For apps that don't create an Uninstall registry entry, point it at a file that only exists after install (e.g. `%ProgramFiles%\7-Zip\7z.exe`). Environment variables like `%ProgramFiles%` are expanded, so the same value works across devices.
- **Version re-checked after install:** If `MinimumVersion` is set (Section 4) and the version is still too old after installing, the job fails because the upgrade didn't take.
- **Registry errors called out:** If verification fails after registry read errors (Section 3), the log notes that the detection may be the problem rather than the install.
- **New `Test-AppInstalled` helper:** Both the "already installed?" check and the post-install check now go through one function. Before, the logic was written out twice; now there's one place to change it, and both checks always use the same detection method.
- **Detection method logged up front:** Every run states whether it's checking the registry or a file path, which makes troubleshooting a failed detection much faster.
- **More useful error message:** It tells you what to do next: set `DetectionPath`, or correct `AppName` to match the exact DisplayName.

**Result:** An install that can't be detected now fails in Datto instead of passing silently, and apps that don't register in Programs and Features can still be checked with a file path.

---

## New Datto Component Variables

Added during this review. All are optional; leave them blank to keep the original behavior.

| Variable | Type | Example | Purpose |
|----------|------|---------|---------|
| `MinimumVersion` | String | `24.08` | Install over older versions instead of skipping; fail if still too old after |
| `DetectionPath` | String | `%ProgramFiles%\7-Zip\7z.exe` | Detect the app by file instead of the registry |
| `RebootUDF` | String | `5` | Datto UDF number to flag devices needing a reboot |

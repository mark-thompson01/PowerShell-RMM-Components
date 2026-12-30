
# Detailed Review: Install-LogitechUnifying_New.ps1

A section-by-section review of the Logitech Unifying Software install script, a Datto RMM component that downloads, verifies, and silently installs Logitech Unifying Software. It compares the original production script (`LogiUnifyerInstaller_Original.ps1`) with the reviewed version (`Install-LogitechUnifying_New.ps1`).

## Review Method

This script is different from the others in this repo: it was written **before** I adopted my AI-assisted review workflow, and it had already been running in production through Datto RMM without issues. It was reviewed before publishing to catch anything that shouldn't go public as-is.

1. **Original:** Script written and deployed in production before the review workflow existed. Preserved unchanged as `LogiUnifyerInstaller_Original.ps1`.
2. **Review:** Full script reviewed with **Claude** (Anthropic) for logic, PowerShell best practices, and Datto RMM behavior.
3. **Analyze:** Every finding is evaluated against how the script actually runs in Datto RMM (SYSTEM context, short-lived job process, StdOut/exit code reporting) before deciding whether a change is needed.
4. **Change:** Accepted findings are applied and documented below with before/after code.
5. **Cross-check:** ⏳ Pending. Section-by-section review of the new version with **GitHub Copilot**.
6. **Test:** ⏳ Pending. Testing the new version in an isolated Windows VM before it replaces the original in Datto.

AI reviewers can be wrong or miss context, so each finding records what the reviewer said, whether it applies in practice, and what (if anything) changed.

## Section Index

| # | Section | Claude Review | Copilot Review |
|---|---------|---------------|----------------|
| 1 | Script Header & Configuration | ✅ Reviewed, changed | ⏳ Pending |
| 2 | Install Detection (`Get-UnifyingInstall`) | ✅ Reviewed, changed | ⏳ Pending |
| 3 | Pre-Install Check (already installed) | ✅ Reviewed, changed (new section) | ⏳ Pending |
| 4 | Download (TLS & progress) | ✅ Reviewed, changed | ⏳ Pending |
| 5 | Signature Verification | ✅ Reviewed, changed | ⏳ Pending |
| 6 | Installer Execution & Cleanup | ✅ Reviewed, changed | ⏳ Pending |
| 7 | Post-Install Verification | ✅ Reviewed, changed | ⏳ Pending |

## Summary of Changes

| Section | Finding | Change |
|---------|---------|--------|
| 1 | No documentation of run context, exit codes, or the pinned installer version | Comment-based help header, section dividers, signer pattern moved to a variable |
| 2 | Registry lookup only existed inline, and could return multiple entries | Moved into `Get-UnifyingInstall`, returns a single entry |
| 3 | Script re-downloaded and reinstalled on every run | New "already installed" check exits 0 before downloading |
| 4 | TLS line replaced the allowed protocols; progress bar slowed downloads | TLS 1.2 added with `-bor`; `$ProgressPreference` set to `SilentlyContinue` |
| 5 | Signer check matched "Logitech" anywhere in the subject; failure log lacked detail | Match on `CN=Logitech`; failure message includes the signer subject |
| 6 | `finally` block was never closed, so the script wouldn't parse | Closed `finally` directly after the cleanup line |
| 7 | Verification duplicated the registry lookup code | Uses `Get-UnifyingInstall`, the same function as the pre-install check |

---

## Section 1: Script Header & Configuration

**Purpose:** Identifies the script and sets the download URL, the temp path for the installer, and (in the new version) the expected certificate signer.

**Reviewer finding (Claude):** The script's only documentation is a one-line comment. Nothing in the script says it runs as SYSTEM, what its exit codes mean, or that the installer version is pinned to a final release that Logitech no longer updates. The expected signer ("Logitech") is also hardcoded in the middle of the signature check instead of being configured with the other values.

**Analysis:** Valid. The script worked fine without any of this, so it's not a functional problem. But a coworker opening the component in Datto, or anyone reading it on GitHub, has to read the entire script to learn how it behaves. The pinned version matters most: Logitech has moved on to Logi Options+ and Logi Bolt, so `unifying252.exe` is the final release and the URL could be retired someday. That should be written down where the next person will see it.

### Before

```powershell
# Logitech Unifying Software - silent install (Datto RMM component script)

$DownloadUrl = "https://download01.logi.com/web/ftp/pub/techsupport/unifying/unifying252.exe"
$InstallerPath = Join-Path $env:TEMP "unifying252.exe"
```

### After

```powershell
<#
.SYNOPSIS
    Silent install of Logitech Unifying Software (Datto RMM component).

.DESCRIPTION
    Checks whether Logitech Unifying Software is already installed and exits
    cleanly if it is. Otherwise downloads the installer, verifies its
    Authenticode signature, installs it silently, and confirms the install
    through the registry uninstall keys. Safe to re-run.

.NOTES
    Runs as:    SYSTEM (Datto RMM component, PowerShell)
    Exit codes: 0 = installed successfully, or already present
                1 = download, signature, install, or verification failure
    Version:    Unifying 2.52 - final release. Logitech has moved on to
                Logi Options+ / Logi Bolt, so this URL is pinned and may
                eventually be retired.
#>

$DownloadUrl   = "https://download01.logi.com/web/ftp/pub/techsupport/unifying/unifying252.exe"
$InstallerPath = Join-Path $env:TEMP "unifying252.exe"
$SignerPattern = "CN=Logitech"   # Expected signer in the certificate subject
```

### What's changing

- **One-line comment → comment-based help:** The `<# ... #>` block uses PowerShell's built-in help format, so `Get-Help .\Install-LogitechUnifying_New.ps1` displays it like help for any cmdlet.
- **`.NOTES` covers the essentials:** Run context (SYSTEM), what exit codes 0 and 1 mean to Datto, and the pinned-version warning are all in the script itself, not only in the README.
- **New `$SignerPattern` variable:** The expected certificate signer is now set at the top with the other configuration values instead of inside the signature check (see Section 5). If Logitech's certificate subject ever changes, there's one obvious place to update it.
- **Aligned assignments and section dividers:** The configuration block is aligned for readability, and each stage of the script now starts with a `# --- Section ---` comment so the flow is easy to scan.
- **`$env:TEMP` unchanged:** Under SYSTEM this resolves to `C:\Windows\Temp`, which is the right place for a throwaway installer.

**Result:** The script explains what it does, how it runs, and what its exit codes mean without anyone needing to read the code or find the README.

---

## Section 2: Install Detection (`Get-UnifyingInstall`)

**Purpose:** Searches the 64-bit and 32-bit Uninstall registry keys for an entry whose DisplayName contains "Unifying".

**Reviewer finding (Claude):** The registry lookup only exists inline at the end of the script. The new pre-install check (Section 3) needs the exact same lookup, so leaving it inline means writing it out twice. The lookup can also return more than one entry if several Uninstall keys match `*Unifying*`.

**Analysis:** Valid. Two copies of the same lookup can drift apart over time: if one gets changed and the other doesn't, the pre-check and the verification would disagree about whether the app is installed. Multiple matches are unlikely for Unifying specifically, but if they did happen, the original's output line would print every matching DisplayName and version mashed together.

### Before

```powershell
$Installed = Get-ItemProperty @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
) -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like "*Unifying*" }
```

### After

```powershell
# Returns the Unifying uninstall entry if present (checks 64-bit and 32-bit hives)
function Get-UnifyingInstall {
    Get-ItemProperty -Path @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
    ) -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -like "*Unifying*" } |
        Select-Object -First 1
}
```

### What's changing

- **Inline code → function:** The lookup is defined once near the top of the script and called by both the pre-install check (Section 3) and the post-install verification (Section 7). One place to change, and both checks always agree.
- **`Select-Object -First 1`:** The function always returns a single entry (or nothing), so output like `$($Installed.DisplayName)` prints one clean name and version.
- **`-Path` named explicitly:** Same behavior as before (`Get-ItemProperty` accepts an array of wildcard paths), but naming the parameter makes it clearer to someone reading the code.
- **Both registry hives still checked:** The 64-bit `Uninstall` key and the 32-bit `WOW6432Node` key are both searched, since a 32-bit installer on 64-bit Windows registers under `WOW6432Node`.
- **`-ErrorAction SilentlyContinue` kept:** On 32-bit Windows the `WOW6432Node` path doesn't exist, and that error is expected noise.

**Result:** One detection function that the pre-check and verification share, returning a single clean result.

---

## Section 3: Pre-Install Check

**Purpose:** New section. Checks whether Unifying is already installed before doing any work, and exits successfully if it is.

**Reviewer finding (Claude):** The original script has no check for an existing install. Every run downloads the installer and runs it, even when Unifying is already on the machine.

**Analysis:** Valid, and the change from this review that matters most for an RMM component. A script that gives the same result whether it runs once or several times is called *idempotent*. That matters in Datto: a job can get queued twice, a tech can run it on a machine that still has the software from last time, or the uninstall step can get skipped. Without a pre-check, each of those means a needless download and reinstall. With it, the job finishes in seconds and reports what's already there.

This also fits how the script is actually used. Unifying is installed temporarily for pairing and then removed with `Uninstall-LogitechUnifying.ps1`, so finding it already installed usually means the uninstall step was missed. That's now visible in the job output instead of hidden by a silent reinstall.

### Before

```powershell
# (no check, the script went straight to the download)

# Older PowerShell defaults can fail on TLS 1.2-only hosts
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

Write-Output "Downloading Logitech Unifying Software..."
```

### After

```powershell
# --- Pre-check: skip if already installed --------------------------------------
$Existing = Get-UnifyingInstall
if ($Existing) {
    Write-Output "Already installed: $($Existing.DisplayName) $($Existing.DisplayVersion). Nothing to do."
    exit 0
}
```

### What's changing

- **Runs before anything else:** The check happens before the TLS setup, the download, and the signature check, so an already-installed machine skips all of it.
- **Uses `Get-UnifyingInstall`:** The same detection as the post-install verification (Section 2), so "already installed" and "verified installed" mean exactly the same thing.
- **`exit 0`, not `exit 1`:** The goal of the job is "Unifying is installed," and it already is, so the job is a success and stays green in Datto.
- **Logs what it found:** The output shows the DisplayName and version found, so the job log makes it obvious the script skipped the install and why.

**Result:** Running the component on a machine that already has Unifying finishes immediately and successfully instead of reinstalling it.

---

## Section 4: Download

**Purpose:** Enables TLS 1.2, then downloads the installer from Logitech's site into the temp folder. A failed download stops the script with exit code 1.

**Reviewer findings (Claude):**

1. The TLS line replaces the entire list of allowed security protocols with TLS 1.2 only, instead of adding TLS 1.2 to whatever is already allowed.
2. In Windows PowerShell 5.1, `Invoke-WebRequest` redraws its progress bar so often that it can make downloads dramatically slower.

**Analysis:**

1. Partially applies. Because each Datto job runs in its own short-lived PowerShell process, replacing the protocol list only affects this one script and has no lasting effect. But the replacement also turns off anything newer that was already allowed, such as TLS 1.3 on systems that support it. Adding to the list instead of replacing it is the correct pattern and costs nothing.
2. Valid. The progress bar is drawn even under SYSTEM, where no one can see it. Turning it off has no downside in an RMM script.

The `try`/`catch` around the download was already correct and is unchanged.

### Before

```powershell
# Older PowerShell defaults can fail on TLS 1.2-only hosts
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

Write-Output "Downloading Logitech Unifying Software..."
try {
    Invoke-WebRequest -Uri $DownloadUrl -OutFile $InstallerPath -UseBasicParsing
}
catch {
    Write-Output "Download failed: $_"
    exit 1
}
```

### After

```powershell
# --- Download --------------------------------------------------------------------
# Add TLS 1.2 to the allowed protocols (older PowerShell defaults can fail on TLS 1.2-only hosts)
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

# The progress bar slows Invoke-WebRequest considerably in Windows PowerShell 5.1
$ProgressPreference = "SilentlyContinue"

Write-Output "Downloading Logitech Unifying Software..."
try {
    Invoke-WebRequest -Uri $DownloadUrl -OutFile $InstallerPath -UseBasicParsing
}
catch {
    Write-Output "Download failed: $_"
    exit 1
}
```

### What's changing

- **`=` → `-bor`:** `-bor` is a bitwise OR. The security protocol setting is a set of flags, so OR-ing in `Tls12` turns that one flag on and leaves every other flag as it was. The old line overwrote all of them with just `Tls12`.
- **New `$ProgressPreference = "SilentlyContinue"`:** Turns off the progress bar for the rest of the script. The download itself is unchanged; it just isn't held up redrawing a bar nobody sees.
- **Comments updated:** Both lines now explain *why* they're there, so neither looks like something safe to delete.
- **`-UseBasicParsing` kept:** It avoids depending on Internet Explorer's engine, which may not be initialized for the SYSTEM account.
- **Download error handling unchanged:** A failed download still logs the error and exits 1, so Datto marks the job failed.

**Result:** Downloads are faster under Windows PowerShell 5.1, and enabling TLS 1.2 no longer turns off other protocols.

---

## Section 5: Signature Verification

**Purpose:** Before running the installer as SYSTEM, confirms it has a valid Authenticode signature from Logitech. If not, the file is deleted and the script exits 1.

**Reviewer findings (Claude):**

1. `-notmatch "Logitech"` accepts any valid certificate with "Logitech" *anywhere* in its subject, not only in the signer's name.
2. When the check fails, the log shows the signature status but not *who* signed the file, which makes troubleshooting harder.

**Analysis:** This check was already the strongest part of the original script. Many installer scripts skip signature verification entirely.

1. Low risk, but worth tightening. `Status -eq "Valid"` already requires a certificate chain trusted by Windows, so an attacker would need a trusted code-signing certificate with "Logitech" somewhere in its subject. Matching on the common name (`CN=`), which identifies the actual signer, removes even that gap.
2. Valid. The most likely real-world failure isn't an attack. It's Logitech changing its certificate subject someday, which would make every install fail the check. Logging the signer subject makes that diagnosable from the Datto job output alone.

**⚠️ To confirm during VM testing:** The `CN=Logitech` pattern was written without access to Logitech's actual certificate. Before deploying, run `(Get-AuthenticodeSignature .\unifying252.exe).SignerCertificate.Subject` against the downloaded installer to confirm the subject contains `CN=Logitech`. If it doesn't, update `$SignerPattern` (Section 1).

### Before

```powershell
# Confirm the file is really signed by Logitech before running it as SYSTEM
$sig = Get-AuthenticodeSignature $InstallerPath
if ($sig.Status -ne "Valid" -or $sig.SignerCertificate.Subject -notmatch "Logitech") {
    Write-Output "Signature check failed (status: $($sig.Status)). Not installing."
    Remove-Item $InstallerPath -Force -ErrorAction SilentlyContinue
    exit 1
}
```

### After

```powershell
# --- Signature check ---------------------------------------------------------------
# Confirm the file is validly signed by Logitech before running it as SYSTEM
$Sig = Get-AuthenticodeSignature $InstallerPath
if ($Sig.Status -ne "Valid" -or $Sig.SignerCertificate.Subject -notmatch $SignerPattern) {
    Write-Output "Signature check failed (status: $($Sig.Status), signer: $($Sig.SignerCertificate.Subject)). Not installing."
    Remove-Item $InstallerPath -Force -ErrorAction SilentlyContinue
    exit 1
}
```

### What's changing

- **`"Logitech"` → `$SignerPattern` (`"CN=Logitech"`):** The match now targets the certificate's common name, the field that identifies who signed the file, instead of any field containing "Logitech." The pattern lives in the configuration block (Section 1).
- **Signer subject added to the failure message:** A failed check now logs something like `status: Valid, signer: CN=...`, so you can tell at a glance whether the file was unsigned, tampered with (`HashMismatch`), or signed by a subject the pattern doesn't expect.
- **`$sig` → `$Sig`:** Capitalized to match the other variables. PowerShell variable names aren't case-sensitive, so this is cosmetic.
- **Status check and cleanup unchanged:** The file must still be `Valid` (trusted chain, untampered), and a failed check still deletes the download and exits 1.

**Result:** The signer check is stricter, and a failure explains itself in the Datto job output.

---

## Section 6: Installer Execution & Cleanup

**Purpose:** Runs the installer silently (`/S`), waits for it to finish, checks its exit code, and deletes the installer from the temp folder afterward.

**Reviewer finding (Claude):** The `finally` block opens but is never closed. Everything after it, including the entire verification section, ends up inside `finally`, and the script is one closing brace short at the end of the file. PowerShell won't parse the script as written.

**Analysis:** Valid, and the only change in this review that fixes something actually broken. The production copy in Datto ran without issues, so the brace was most likely lost when the script was copied out for this repo. It's documented here because the Original in this folder is preserved exactly as it was submitted for review.

Simply adding the missing brace at the end of the file would let the script parse, but it would be the wrong fix. The verification code and its `exit` calls would still be inside `finally`, which is meant only for cleanup that has to happen no matter what. Exiting from inside `finally` makes the flow hard to follow. The right fix is to close the block right after the cleanup line.

### Before

```powershell
Write-Output "Installing Logitech Unifying Software silently..."
try {
    $proc = Start-Process -FilePath $InstallerPath -ArgumentList "/S" -Wait -PassThru -NoNewWindow
    Write-Output  "Installer exit code: $($proc.ExitCode)"
    if ($proc.ExitCode -ne 0) { exit 1 }
}
catch {
    Write-Output "Installation failed: $_"
    exit 1
}
finally {
    Remove-Item $InstallerPath -Force -ErrorAction SilentlyContinue

$Installed = Get-ItemProperty @(
    # ... verification code continues inside finally, and the block is never closed ...
```

### After

```powershell
# --- Install -------------------------------------------------------------------------
Write-Output "Installing Logitech Unifying Software silently..."
try {
    $Proc = Start-Process -FilePath $InstallerPath -ArgumentList "/S" -Wait -PassThru -NoNewWindow
    Write-Output "Installer exit code: $($Proc.ExitCode)"
    if ($Proc.ExitCode -ne 0) { exit 1 }
}
catch {
    Write-Output "Installation failed: $_"
    exit 1
}
finally {
    Remove-Item $InstallerPath -Force -ErrorAction SilentlyContinue
}
```

### What's changing

- **Closing `}` added after `Remove-Item`:** `finally` now contains only the cleanup, and the verification section (Section 7) runs after the whole `try`/`catch`/`finally` instead of inside it.
- **Cleanup still guaranteed:** PowerShell runs a `finally` block even when `try` or `catch` calls `exit`, so the installer is deleted from `C:\Windows\Temp` whether the install succeeds, returns a non-zero code, or throws.
- **Exit code logic unchanged:** Any non-zero installer exit code still exits 1. That's correct for this installer, which returns 0 on success when run with `/S`.
- **`$proc` → `$Proc`, double space removed:** Cosmetic only, to match the other variables.
- **`-NoNewWindow` kept:** It has no visible effect under SYSTEM, but it's harmless and keeps the call identical when testing interactively.

**Result:** The script parses, cleanup happens in exactly one place, and verification runs as a normal step after the install.

---

## Section 7: Post-Install Verification

**Purpose:** After the installer reports success, confirms Unifying actually shows up in the registry. Exits 0 if found, 1 if not.

**Reviewer finding (Claude):** The verification writes out its own copy of the registry lookup, which duplicates the lookup the new pre-install check needs (see Section 2).

**Analysis:** Valid, and resolved by the shared function from Section 2. The verification logic itself was already correct: a missing registry entry fails the job (`exit 1`) instead of logging a warning and passing. That's the right default for an RMM component, since some installers return 0 even when the install doesn't take.

### Before

```powershell
$Installed = Get-ItemProperty @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
) -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like "*Unifying*" }

if ($Installed) {
    Write-Output "Installed: $($Installed.DisplayName) $($Installed.DisplayVersion)"
    exit 0
} else {
    Write-Output "Verification failed: Unifying not found in uninstall keys."
    exit 1
}
```

### After

```powershell
# --- Verify --------------------------------------------------------------------------
$Installed = Get-UnifyingInstall
if ($Installed) {
    Write-Output "Installed: $($Installed.DisplayName) $($Installed.DisplayVersion)"
    exit 0
}
else {
    Write-Output "Verification failed: Unifying not found in uninstall keys."
    exit 1
}
```

### What's changing

- **Inline lookup → `Get-UnifyingInstall`:** Four lines of registry code become one function call, the same one the pre-install check uses. The two checks can't drift apart.
- **Single result:** Because the function returns at most one entry (Section 2), the success message always prints one clean name and version.
- **Moved out of `finally`:** As a result of the fix in Section 6, this section now runs as its own step instead of inside the cleanup block.
- **Pass/fail behavior unchanged:** Found → `exit 0`; not found → `exit 1`, so an install that doesn't take still fails the job in Datto.
- **`else` on its own line:** Formatting only, to match the rest of the script.

**Result:** Verification uses the same detection as the pre-install check, and still fails the job if the install didn't take.

---

## New Datto Component Variables

None. This review didn't add any component variables, so the component is configured exactly as before.

## Remaining Steps

- [ ] Review each section of `Install-LogitechUnifying_New.ps1` with GitHub Copilot and record findings in this document
- [ ] Test in an isolated Windows VM: fresh install, re-run on an installed machine (Section 3), and the uninstall with `Uninstall-LogitechUnifying.ps1`
- [ ] Confirm the installer's certificate subject matches `CN=Logitech` (Section 5)
- [ ] Replace the original script in Datto RMM with the new version

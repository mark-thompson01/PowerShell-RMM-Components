# Detailed Review: Remove-EntraDeviceJoin.ps1

A finding-by-finding review of a Datto RMM component that removes a device's Microsoft Entra ID (formerly Azure AD) join during endpoint provisioning. It compares the original script (`Remove-EntraIDAccount_Original.ps1`) with the rewritten version (`Remove-EntraDeviceJoin.ps1`).

## From the Original to the New Version

**Where it started.** This is one of my earliest PowerShell scripts. I was just getting started with scripting and automation, and I used ChatGPT to generate scripts and took what it gave me mostly as is. I often typed them out by hand because I enjoy it, but I had no real review process. It was the wild west.

**What I saw when I came back to it.** After learning a lot more PowerShell, it looked like exactly what it was: a script copied from ChatGPT. It reads well, with numbered steps, clear messages, and a `try`/`catch`. But it checked the join status and then ignored the answer. I wasn't sure the registry keys were the right ones, the `catch` block didn't log the error, and the final status check didn't explain anything.

**What GitHub Copilot added.** Going line by line, it pointed out that the 10-second wait proved nothing, that "Completed" would print even if every step had failed, and that the registry cleanup reached much further than I'd realized. It also raised things I had never heard of, so I wrote down my questions as I went. The answers are in the findings below.

**What changed the direction.** The registry cleanup worried me most. I first expected to make it safer. Once I understood that those keys hold device management data and not the Entra join, the better fix was to remove it. What started as a few `if`/`else` changes became a rewrite built around one idea: check first, act only if needed, then prove it worked.

**How I work now.** A generated script gets reviewed by a different AI model than the one that wrote it, using prompts I've written for the job. I moved from Microsoft Copilot to GitHub Copilot for that step because it suits code better, and I've added PSScriptAnalyzer. Testing in an isolated VM comes before production.

I kept the original here unchanged because the gap between the two versions shows what I've learned.

**Why the name changed:** the script disconnects a *device* from Entra ID. It doesn't remove a user account, so the old name was misleading.

## Review Method

1. **Original:** Generated with **ChatGPT**. Preserved as `Remove-EntraIDAccount_Original.ps1`.
2. **Review:** I read through it myself first, then had **GitHub Copilot** explain it line by line, including what could go wrong and what else it could affect.
3. **Analyze:** I worked through the findings and my open questions with **Claude** (Anthropic), checking them against how the script runs in Datto RMM (as SYSTEM) and against Microsoft's documentation.
4. **Rewrite:** Claude drafted the new version from the accepted findings.
5. **Lint:** Both versions were checked with **PSScriptAnalyzer**.
6. **Test:** The logic was checked with a stand-in for `dsregcmd`. Tests on a real Windows VM are ⏳ **pending**. See [Testing](#testing).

AI reviewers can be wrong or miss context, so each finding records who caught it, whether it applies in practice, and what (if anything) changed.

## Summary of Findings

| # | Finding | Caught by | Decision |
|---|---------|-----------|----------|
| 1 | [Leaves without checking if the device is joined](#finding-1-leaving-without-checking) | Me | ✅ Changed |
| 2 | [A fixed 10-second wait proves nothing](#finding-2-the-fixed-wait) | Copilot | ✅ Changed |
| 3 | [Registry cleanup deletes far too much](#finding-3-registry-cleanup) | Copilot, me | ✅ Removed |
| 4 | [Joined and registered are different states](#finding-4-joined-vs-registered) | Claude | ✅ Changed |
| 5 | [The catch block hides the error](#finding-5-hidden-error-details) | Me, Copilot | ✅ Changed |
| 6 | [Says "Completed" even when it failed](#finding-6-false-success) | Me, Copilot | ✅ Changed |
| 7 | [Nothing stops it running on a domain-joined device](#finding-7-domain-joined-devices) | Copilot | ✅ Changed |
| 8 | [Doesn't check that it's elevated](#finding-8-elevation) | Copilot | ✅ Changed |
| 9 | [No backup or rollback](#finding-9-backup-and-rollback) | Copilot | ➖ No longer needed |
| 10 | [Cached sign-ins may remain](#finding-10-cached-sign-ins) | Copilot | ➖ No change |
| 11 | [Could break SSO, VPN, and other services](#finding-11-wider-side-effects) | Copilot | ➖ No change |
| 12 | [`Write-Log` is a built-in name in some versions](#finding-12-function-name) | PSScriptAnalyzer | ✅ Changed |

## Lessons Learned

1. **Running without errors isn't the same as working.** In a simulated run where the device never left Entra ID, the original still printed "Completed" and returned exit code 0. Datto would show that as a successful job.
2. **Check first, act second, then prove it.** The original only acted. Most of the rewrite is the checking on either side of one command.
3. **Know what a delete covers before running it.** `-Recurse -Force` on a parent key removes everything below it, including things that have nothing to do with the task.
4. **Running as SYSTEM solves permissions, not visibility.** SYSTEM can change almost anything on a device, but it can't see everything a signed-in user can.
5. **Clean lint doesn't mean correct.** PSScriptAnalyzer found nothing wrong with the original. It checks how code is written, not whether the logic makes sense.
6. **No single reviewer caught everything.** I spotted the missing check, Copilot caught the fixed wait, Claude caught the joined vs. registered gap, and PSScriptAnalyzer flagged a name in Claude's own rewrite.
7. **Ask what you don't understand.** I didn't know what OMA-DM was when I started this review, and the script was deleting its registry keys.

---

## Original Script

The version submitted for review, before any changes.

```powershell
Write-Output "===== Azure AD Removal Script Starting"

# Step 1: Check current status
Write-Output "`n[1] Checking Azure AD Join Status..."
dsregcmd /status

# Step 2: Leave Azure AD
Write-Output "`n[2] Attempting to leave Azure AD..."
dsregcmd /leave

Start-Sleep -Seconds 10

# Step 3: Cleanup leftover enrollment artifacts
Write-Output "`n[3] Cleaning up enrollment registry keys..."

$paths = @(
    "HKLM:\SOFTWARE\Microsoft\Enrollments",
    "HKLM:\SOFTWARE\Microsoft\Enrollments\Status",
    "HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Accounts",
    "HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Logger"
)

foreach ($path in $paths) {
    if (Test-Path $path) {
        try {
            Remove-Item -Path $path -Recurse -Force -ErrorAction Stop
            Write-Output "Removed: $path"
        } catch {
            Write-Output "Failed to remove: $path"
        }
    } else {
        Write-Output "Not found: $path"
    }
}

# Step 4: Verify status again
Write-Output "`n[4] Verifying Azure AD status after removal..."
dsregcmd /status

Write-Output "`n===== Azure AD Removal Script Completed"
```

---

## Finding 1: Leaving Without Checking

**What I caught:** the script prints the join status, then goes straight to `dsregcmd /leave`. It never uses the status to decide whether leaving is needed. I thought it should be an `if`/`else`.

**Analysis:** Correct. The status output was only there for a person to read. The script itself ignored it.

**Before:**

```powershell
# Step 1: Check current status
Write-Output "`n[1] Checking Azure AD Join Status..."
dsregcmd /status

# Step 2: Leave Azure AD
Write-Output "`n[2] Attempting to leave Azure AD..."
dsregcmd /leave
```

**After:** a function turns the `dsregcmd` text into values the script can test.

```powershell
function Get-JoinState {
    # Turns the "Name : Value" lines from dsregcmd /status into something we can test.
    $state = @{}
    foreach ($line in (& $DsRegCmd /status)) {
        if ($line -match '^\s*(AzureAdJoined|DomainJoined|TenantName|TenantId|DeviceId)\s*:\s*(.+?)\s*$') {
            $state[$Matches[1]] = $Matches[2]
        }
    }
    if ($state['AzureAdJoined'] -notin 'YES', 'NO' -or $state['DomainJoined'] -notin 'YES', 'NO') {
        throw 'Could not read AzureAdJoined / DomainJoined from dsregcmd /status.'
    }
    $state
}
```

Those values then decide what happens:

```powershell
# --- Step 2: Leave, only if joined ---
if ($before['AzureAdJoined'] -eq 'NO') {
    Write-Status 'Device is not Entra joined. Skipping dsregcmd /leave.'
}
elseif ($DryRun) {
    Write-Status ('DRY RUN: would leave tenant {0}, DeviceId {1}.' -f $before['TenantName'], $before['DeviceId'])
}
else {
    # Keep the DeviceId in the log. It identifies the object to clean up in Entra ID.
    Write-Status ('Leaving tenant {0} ({1}), DeviceId {2}' -f $before['TenantName'], $before['TenantId'], $before['DeviceId'])
    & $DsRegCmd /leave
    Write-Status "dsregcmd /leave exit code: $LASTEXITCODE"
```

The `else` block continues in [Finding 2](#finding-2-the-fixed-wait).

**What's changing:**

- **`-match` with a pattern:** `dsregcmd` outputs plain text, such as `AzureAdJoined : YES`. The pattern picks out five fields and ignores the rest.
- **`$Matches[1]` and `$Matches[2]`:** the field name and its value. Each pair is stored in a hashtable, so the script can ask for `$before['AzureAdJoined']`.
- **The `throw`:** if the join state can't be read, the script stops. Guessing would be worse.
- **The DeviceId is logged:** it identifies the device's record in Entra ID, in case that needs cleaning up later.

**Result:** In a simulated run on a device that wasn't joined, the original ran `/leave` anyway. The new version skips it and says so.

---

## Finding 2: The Fixed Wait

**What Copilot caught:** `Start-Sleep -Seconds 10` doesn't confirm that the removal finished. It could take longer, or the command may have already failed.

**Analysis:** Correct, and this is a basic logic flaw. The script waits, then carries on no matter what happened.

**Before:**

```powershell
dsregcmd /leave

Start-Sleep -Seconds 10
```

**After:**

```powershell
# --- Step 3: Wait for proof, not for a timer ---
$deadline = (Get-Date).AddSeconds($TimeoutSeconds)
do {
    Start-Sleep -Seconds $PollSeconds
    $after = Get-JoinState
} while ($after['AzureAdJoined'] -eq 'YES' -and (Get-Date) -lt $deadline)

if ($after['AzureAdJoined'] -eq 'YES') {
    throw "Device is still Entra joined after $TimeoutSeconds seconds."
}
Write-Status 'Confirmed: AzureAdJoined=NO'
```

**What's changing:**

- **`do { } while ( )`:** checks the join state every 5 seconds and stops as soon as the device has left.
- **`$deadline`:** gives up after 90 seconds, so the job can't hang.
- **The `if` after the loop:** the loop can end for two reasons, success or timeout. This tells them apart and fails the job on a timeout.

The `/leave` exit code is logged to help with troubleshooting, but it doesn't decide the result. The join state does.

**Result:** The script continues only once the device reports that it has left.

---

## Finding 3: Registry Cleanup

**What I caught:** I questioned whether these were the right registry keys at all.

**What Copilot caught:** these are broad, system-wide keys. `Enrollments` can hold records from any MDM provider, and deleting it with `-Recurse` removes everything inside it. That includes `Status`, which the script lists separately.

**Analysis:** The keys are real, but they're for a different job. They hold **MDM enrollment** data, used by management tools such as Intune. They don't hold the Entra join.

| Registry path (under `HKLM:\SOFTWARE\Microsoft`) | What it holds |
|---|---|
| `Enrollments` | MDM enrollment records, plus keys that belong to Windows |
| `Enrollments\Status` | Status for each enrollment |
| `Provisioning\OMADM\Accounts` | The management account for each enrollment |
| `Provisioning\OMADM\Logger` | Management logging data |

**OMA-DM** is the protocol Windows uses to communicate with an MDM service.

In a [Microsoft Q&A answer](https://learn.microsoft.com/en-us/answers/a/211319) about clearing stuck enrollments, Microsoft support staff suggest deleting only the GUID-named keys. They warn against deleting `Context`, `Ownership`, `Status`, and `ValidNodePaths`. The original tried to delete all of them.

**Before:**

```powershell
$paths = @(
    "HKLM:\SOFTWARE\Microsoft\Enrollments",
    "HKLM:\SOFTWARE\Microsoft\Enrollments\Status",
    "HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Accounts",
    "HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Logger"
)

foreach ($path in $paths) {
    if (Test-Path $path) {
        try {
            Remove-Item -Path $path -Recurse -Force -ErrorAction Stop
            Write-Output "Removed: $path"
        } catch {
            Write-Output "Failed to remove: $path"
        }
    } else {
        Write-Output "Not found: $path"
    }
}
```

**After:** the script deletes nothing. It reports any MDM enrollment it finds.

```powershell
function Get-MdmEnrollment {
    # Only GUID keys with a UPN are reported. Windows has its own keys in here too.
    $hklm = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', 'Registry64')
    $root = $hklm.OpenSubKey('SOFTWARE\Microsoft\Enrollments')
    if (-not $root) { return }
    foreach ($name in $root.GetSubKeyNames()) {
        if ($name -notmatch '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$') { continue }
        $key = $root.OpenSubKey($name)
        if ($key.GetValue('UPN')) {
            '{0}: Provider={1}, UPN={2}' -f $name, $key.GetValue('ProviderID'), $key.GetValue('UPN')
        }
    }
}
```

**What's changing:**

- **Read-only:** `OpenSubKey` opens a key for reading, so this function can't change anything.
- **GUID filter:** skips the keys that belong to Windows.
- **UPN check:** an enrollment tied to a user's account has a UPN (the sign-in name). Keys without one are ignored.
- **`Registry64`:** reads the real 64-bit registry even if the script is started from a 32-bit process.

**Why report instead of a narrower delete:** this component is for endpoints that aren't managed by an MDM, so there should be nothing to clean up. If something does turn up, it should be looked at before it's deleted.

**My question: could the original cause problems if Intune were set up later?**
Possibly. Intune stores its enrollment records under `Enrollments`. Removing old records shouldn't matter, but the original also targeted the keys Microsoft support staff say to keep. I haven't confirmed what happens if those are missing. The new version leaves them alone. On any device where they've been deleted, compare `Enrollments` with an untouched device and test one enrollment before a wider rollout.

**Other points Copilot raised about the cleanup.** These no longer apply, because the new version doesn't delete registry keys:

| What Copilot caught | Assessment |
|---|---|
| "Not found" can't tell a missing key from one that couldn't be read | Correct. The message could be misleading. |
| `-Force` can get past normal protections | Correct that it makes a broad delete riskier. It doesn't override registry permissions. |
| Keys can be recreated while the script runs | Possible. The script never checked again after deleting. |
| Related services aren't restarted, and may behave unexpectedly without their registry data | Possible. Another reason not to delete it. |

**Result:** The riskiest part of the script is gone.

---

## Finding 4: Joined vs. Registered

**What Claude caught:** a device can be connected to Entra ID in two ways, and the original only handles one.

| | Entra joined | Entra registered |
|---|---|---|
| **Typical cause** | Work account used during Windows setup | Work account added in an app or in Settings |
| **Belongs to** | The whole device | One user's profile |
| **Removed by** | `dsregcmd /leave` | **Disconnect** in Settings > Accounts > Access work or school |
| **Field in `dsregcmd /status`** | `AzureAdJoined` | `WorkplaceJoined` |

**Analysis:** Microsoft's [dsregcmd documentation](https://learn.microsoft.com/entra/identity/devices/troubleshoot-device-dsregcmd) says user state, including `WorkplaceJoined`, is only valid when the command runs as that user. Datto runs the script as SYSTEM. If the test account was only registered, the original could finish without removing it, and nothing in the output would say so.

**Before:** not handled.

**After:** the script looks in each signed-in user's part of the registry.

```powershell
function Get-WorkAccount {
    # "Registered" accounts are stored per user. SYSTEM cannot see them in dsregcmd /status,
    # so check each loaded user hive. Signed-out users are not loaded and are not checked.
    $users = [Microsoft.Win32.RegistryKey]::OpenBaseKey('Users', 'Registry64')
    foreach ($sid in $users.GetSubKeyNames()) {
        if ($sid -notmatch '^S-1-(5-21|12-1)-[\d-]+$') { continue }
        $joinInfo = $users.OpenSubKey("$sid\Software\Microsoft\Windows NT\CurrentVersion\WorkplaceJoin\JoinInfo")
        if (-not $joinInfo) { continue }
        foreach ($name in $joinInfo.GetSubKeyNames()) {
            'User {0}: {1}' -f $sid, $joinInfo.OpenSubKey($name).GetValue('UserEmail')
        }
    }
}
```

**What's changing:**

- **`HKEY_USERS`:** each signed-in user's registry settings are loaded here under their SID, where SYSTEM can read them.
- **The SID filter:** keeps real users (`S-1-5-21` for local and domain, `S-1-12-1` for Entra) and skips built-in accounts.

**Limitations:**

- Users who are signed out aren't loaded, so they aren't checked.
- The script reports a registered account but doesn't remove it. That has to be done from the user's own session.

**Result:** A leftover registration returns exit code 2, instead of looking like a success.

---

## Finding 5: Hidden Error Details

**What I caught:** the `catch` block seemed to be missing error logging.

**What Copilot caught:** it prints a failure message but leaves out the actual error, and the script carries on.

**Before:**

```powershell
try {
    Remove-Item -Path $path -Recurse -Force -ErrorAction Stop
    Write-Output "Removed: $path"
} catch {
    Write-Output "Failed to remove: $path"
}
```

"Failed to remove" doesn't say *why*. It could be permissions, a locked key, or something else.

**After:** one `catch` covers the whole script.

```powershell
catch {
    Write-Status "$($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))" 'ERROR'
    Write-Status '===== Failed =====' 'ERROR'
    exit 1
}
```

**What's changing:**

- **`$_.Exception.Message`:** the actual error text.
- **`ScriptLineNumber`:** the line that failed.
- **`exit 1`:** tells Datto the job failed.

Together with `$ErrorActionPreference = 'Stop'` at the top, any PowerShell error now ends up here.

**Result:** A failed removal now looks like this (timestamps removed):

```text
[ERROR] Device is still Entra joined after 90 seconds. (line 120)
[ERROR] ===== Failed =====
```

---

## Finding 6: False Success

**What I caught:** the final `dsregcmd /status` isn't explained, so whoever reads the output has to work out what it means.

**What Copilot caught:** the "Completed" message prints even if `/leave` or the cleanup failed. It only means the script reached the end. There's also no success or failure exit code.

**Analysis:** This is the most serious logic problem. Datto uses the exit code to decide whether a job passed, and the original never set one.

**Before:**

```powershell
# Step 4: Verify status again
Write-Output "`n[4] Verifying Azure AD status after removal..."
dsregcmd /status

Write-Output "`n===== Azure AD Removal Script Completed"
```

**After:**

```powershell
# --- Step 4: Report leftovers, delete nothing ---
$leftovers = @(Get-WorkAccount | ForEach-Object { "Work account registration - $_" })
$leftovers += @(Get-MdmEnrollment | ForEach-Object { "MDM enrollment - $_" })
foreach ($item in $leftovers) { Write-Status $item 'WARN' }

if ($DryRun) {
    Write-Status '===== Dry run finished. Nothing was changed. ====='
    exit 0
}
if ($leftovers.Count -gt 0) {
    Write-Status "===== Not Entra joined, but $($leftovers.Count) leftover(s) need review =====" 'WARN'
    exit 2
}
Write-Status '===== Success: not Entra joined, no leftovers found ====='
exit 0
```

| Exit code | Meaning |
|---|---|
| 0 | Not Entra joined, and no leftovers found |
| 1 | Failed, or refused to run |
| 2 | Not Entra joined, but something needs a manual look |

**Result:** Same simulated failure, where `/leave` fails and the device stays joined:

| | Original | New version |
|---|---|---|
| Last line | `===== Azure AD Removal Script Completed` | `[ERROR] ===== Failed =====` |
| Exit code | 0 | 1 |

---

## Finding 7: Domain-Joined Devices

**What Copilot caught:** running this on a domain-joined, hybrid-joined, or heavily managed device could trigger re-enrollment. It also said an administrator or tenant could reverse the removal.

**My question: when would a removal be reversed?**
Mainly on hybrid-joined devices. Microsoft's [device FAQ](https://learn.microsoft.com/entra/identity/devices/faq) says to turn off automatic registration first, because a scheduled task will otherwise register the device again.

**Analysis:** This component is meant to run **before** the domain join. Nothing in the original enforced that.

**Before:** not checked.

**After:**

```powershell
$before = Get-JoinState
Write-Status ('Before: AzureAdJoined={0}, DomainJoined={1}' -f $before['AzureAdJoined'], $before['DomainJoined'])

if ($before['DomainJoined'] -eq 'YES') {
    throw 'Device is already domain joined. This component is for provisioning only. Nothing was changed.'
}
```

**Result:** If it's run on the wrong device by mistake, it stops before changing anything.

---

## Finding 8: Elevation

**What Copilot caught:** the script doesn't require or check for elevation.

**Analysis:** Datto runs it as SYSTEM, so this doesn't matter in normal use. It matters when the script is run by hand, such as during VM testing.

**Before:** not checked.

**After:**

```powershell
# --- Step 1: Check before acting ---
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin  = ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not ($identity.IsSystem -or $isAdmin)) { throw 'Must run as SYSTEM or an elevated administrator.' }
```

**Result:** A clear message at the start, instead of a confusing failure later.

---

## Finding 9: Backup and Rollback

**What Copilot caught:** there's no backup, so a partly finished cleanup can't be undone.

**Analysis:** Correct for the original. The new version doesn't delete anything from the registry, so there's nothing to back up. The one change it makes, leaving Entra ID, can be reversed by joining again.

**Decision:** No longer needed.

---

## Finding 10: Cached Sign-Ins

**What Copilot caught:** existing Microsoft sign-ins or cached credentials may remain.

**My question: could the script find these and delete them?**
It could try, but it shouldn't. They're spread across several places in each user's profile, and deleting the wrong thing could sign someone out or break their apps. If the account was only used for setup, removing its whole Windows profile is cleaner and easier to check.

**Decision:** No change. That would be a separate job.

---

## Finding 11: Wider Side Effects

**What Copilot caught:** leaving Entra ID could affect SSO, Conditional Access, Windows Hello for Business, VPN, Wi-Fi certificates, Company Portal, compliance policies, and Configuration Manager co-management.

**Analysis:** These are real risks on a device that's already in use. This script runs during provisioning, before the user has the device. The MDM items only apply where an MDM is in use.

**My questions:**

**What does "break Entra-dependent SSO" mean?**
An Entra-joined device has its own identity, which helps sign users in to work apps automatically. Once the device leaves, sign-ins on *that device* lose that help. SSO settings in the tenant don't change.

**Does `/leave` stop the device from joining or registering again later?**
No. It removes the current join and doesn't block a future one.

**What could be left behind in Entra ID?**
Possibly the device's record. Microsoft's [device FAQ](https://learn.microsoft.com/entra/identity/devices/faq) notes that joining and leaving repeatedly can create duplicates. The script logs the DeviceId so the right record can be found.

**Decision:** No change. The [domain check](#finding-7-domain-joined-devices) helps keep it to devices still being set up.

---

## Finding 12: Function Name

**What PSScriptAnalyzer caught:** the first draft of the new version named its logging function `Write-Log`, which is a built-in command in some versions of PowerShell (`PSAvoidOverwritingBuiltInCmdlets`).

**Analysis:** It isn't built in to Windows PowerShell 5.1, which this script targets, so it wouldn't have caused a problem here. Renaming it costs nothing.

**Before:**

```powershell
function Write-Log {
```

**After:**

```powershell
function Write-Status {
    param([string]$Message, [string]$Level = 'INFO')
    Write-Output ('{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message)
}
```

**Result:** No PSScriptAnalyzer findings.

---

## Other Additions

These didn't come from a finding.

**Dry run.** Set a Datto component variable named `DryRun` to `true` to see what the script would do without changing anything.

```powershell
$DryRun         = $env:DryRun -eq 'true'
```

**32-bit support.** `dsregcmd.exe` is a 64-bit program, and a 32-bit process can't see it in `System32`. Windows provides the `Sysnative` path for this.

```powershell
# A 32-bit process cannot see dsregcmd.exe in System32, so go through Sysnative.
$systemFolder = 'System32'
if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
    $systemFolder = 'Sysnative'
}
$DsRegCmd = "$env:SystemRoot\$systemFolder\dsregcmd.exe"
```

---

## Testing

### Logic checks (completed)

Run in PowerShell 7 on Linux with a stand-in for `dsregcmd`. The elevation check was skipped, the two registry lookups were replaced with test values, and the wait was shortened. These confirm the script's decisions, not its effect on Windows.

| Scenario | Exit code | Result |
|---|---|---|
| Joined device leaves normally | 0 | ✅ Confirmed `AzureAdJoined=NO` |
| Device isn't joined | 0 | ✅ `/leave` not run |
| `/leave` fails and the device stays joined | 1 | ✅ Reported as failed |
| `/leave` returns an error, but the device did leave | 0 | ✅ Join state decided the result |
| Device is already domain joined | 1 | ✅ Stopped, `/leave` not run |
| `dsregcmd` output can't be read | 1 | ✅ Stopped, `/leave` not run |
| Dry run on a joined device | 0 | ✅ `/leave` not run |
| Not joined, but a registered account is found | 2 | ✅ Flagged for review |
| Leaves, but leftovers are found | 2 | ✅ Flagged for review |

**PSScriptAnalyzer 1.23.0:** no findings in either the original or the final version.

### Windows VM tests

Take a snapshot and confirm that a local administrator can sign in before starting. Entra accounts can't sign in to the device once it has left.

| # | Test | Expected result | Result |
|---|---|---|---|
| 1 | Dry run on an Entra-joined VM | Reports the tenant and DeviceId, and the device stays joined | ⏳ Not run |
| 2 | Run as SYSTEM on an Entra-joined VM | `AzureAdJoined` changes to `NO`, exit code 0 or 2 | ⏳ Not run |
| 3 | Restart and sign in as the local administrator | Sign-in works | ⏳ Not run |
| 4 | Run with a registered account signed in | Account is listed, exit code 2 | ⏳ Not run |
| 5 | Run on a VM that was never joined | `/leave` is skipped, exit code 0 | ⏳ Not run |
| 6 | Run on a domain-joined VM | Refuses to run, exit code 1 | ⏳ Not run |
| 7 | Run without elevation | Refuses to run, exit code 1 | ⏳ Not run |
| 8 | Join the VM to the domain after test 2 | Domain join succeeds | ⏳ Not run |
| 9 | Join the VM to Entra ID again | Join succeeds | ⏳ Not run |

---

## Final Script

The new version, with all accepted changes applied.

```powershell
<#
.SYNOPSIS
    Removes a Microsoft Entra device join during endpoint provisioning, then proves it worked.

.DESCRIPTION
    Datto RMM component. Runs as SYSTEM, after the local account is set up and BEFORE the
    component that joins the endpoint to the Windows domain.

    1. Reads the join state and decides whether anything needs to be done.
    2. Runs dsregcmd /leave only if the device is Entra joined.
    3. Polls until the device reports it has left, instead of sleeping for a fixed time.
    4. Reports (does not delete) per-user work account registrations and MDM enrollments.

    It does not delete registry keys, user profiles, or the device object in Entra ID.

.NOTES
    Target:   Windows PowerShell 5.1
    Datto variable (optional): DryRun = true   Reports what would happen, changes nothing.

    Exit 0 = Device is not Entra joined and nothing was left behind
    Exit 1 = Failed or refused to run
    Exit 2 = Not Entra joined, but leftovers were found that need a manual look
#>

$ErrorActionPreference = 'Stop'
$TimeoutSeconds = 90
$PollSeconds    = 5
$DryRun         = $env:DryRun -eq 'true'

# A 32-bit process cannot see dsregcmd.exe in System32, so go through Sysnative.
$systemFolder = 'System32'
if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
    $systemFolder = 'Sysnative'
}
$DsRegCmd = "$env:SystemRoot\$systemFolder\dsregcmd.exe"

function Write-Status {
    param([string]$Message, [string]$Level = 'INFO')
    Write-Output ('{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message)
}

function Get-JoinState {
    # Turns the "Name : Value" lines from dsregcmd /status into something we can test.
    $state = @{}
    foreach ($line in (& $DsRegCmd /status)) {
        if ($line -match '^\s*(AzureAdJoined|DomainJoined|TenantName|TenantId|DeviceId)\s*:\s*(.+?)\s*$') {
            $state[$Matches[1]] = $Matches[2]
        }
    }
    if ($state['AzureAdJoined'] -notin 'YES', 'NO' -or $state['DomainJoined'] -notin 'YES', 'NO') {
        throw 'Could not read AzureAdJoined / DomainJoined from dsregcmd /status.'
    }
    $state
}

function Get-WorkAccount {
    # "Registered" accounts are stored per user. SYSTEM cannot see them in dsregcmd /status,
    # so check each loaded user hive. Signed-out users are not loaded and are not checked.
    $users = [Microsoft.Win32.RegistryKey]::OpenBaseKey('Users', 'Registry64')
    foreach ($sid in $users.GetSubKeyNames()) {
        if ($sid -notmatch '^S-1-(5-21|12-1)-[\d-]+$') { continue }
        $joinInfo = $users.OpenSubKey("$sid\Software\Microsoft\Windows NT\CurrentVersion\WorkplaceJoin\JoinInfo")
        if (-not $joinInfo) { continue }
        foreach ($name in $joinInfo.GetSubKeyNames()) {
            'User {0}: {1}' -f $sid, $joinInfo.OpenSubKey($name).GetValue('UserEmail')
        }
    }
}

function Get-MdmEnrollment {
    # Only GUID keys with a UPN are reported. Windows has its own keys in here too.
    $hklm = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', 'Registry64')
    $root = $hklm.OpenSubKey('SOFTWARE\Microsoft\Enrollments')
    if (-not $root) { return }
    foreach ($name in $root.GetSubKeyNames()) {
        if ($name -notmatch '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$') { continue }
        $key = $root.OpenSubKey($name)
        if ($key.GetValue('UPN')) {
            '{0}: Provider={1}, UPN={2}' -f $name, $key.GetValue('ProviderID'), $key.GetValue('UPN')
        }
    }
}

try {
    Write-Status '===== Entra device join removal starting ====='

    # --- Step 1: Check before acting ---
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $isAdmin  = ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not ($identity.IsSystem -or $isAdmin)) { throw 'Must run as SYSTEM or an elevated administrator.' }

    $before = Get-JoinState
    Write-Status ('Before: AzureAdJoined={0}, DomainJoined={1}' -f $before['AzureAdJoined'], $before['DomainJoined'])

    if ($before['DomainJoined'] -eq 'YES') {
        throw 'Device is already domain joined. This component is for provisioning only. Nothing was changed.'
    }

    # --- Step 2: Leave, only if joined ---
    if ($before['AzureAdJoined'] -eq 'NO') {
        Write-Status 'Device is not Entra joined. Skipping dsregcmd /leave.'
    }
    elseif ($DryRun) {
        Write-Status ('DRY RUN: would leave tenant {0}, DeviceId {1}.' -f $before['TenantName'], $before['DeviceId'])
    }
    else {
        # Keep the DeviceId in the log. It identifies the object to clean up in Entra ID.
        Write-Status ('Leaving tenant {0} ({1}), DeviceId {2}' -f $before['TenantName'], $before['TenantId'], $before['DeviceId'])
        & $DsRegCmd /leave
        Write-Status "dsregcmd /leave exit code: $LASTEXITCODE"

        # --- Step 3: Wait for proof, not for a timer ---
        $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
        do {
            Start-Sleep -Seconds $PollSeconds
            $after = Get-JoinState
        } while ($after['AzureAdJoined'] -eq 'YES' -and (Get-Date) -lt $deadline)

        if ($after['AzureAdJoined'] -eq 'YES') {
            throw "Device is still Entra joined after $TimeoutSeconds seconds."
        }
        Write-Status 'Confirmed: AzureAdJoined=NO'
    }

    # --- Step 4: Report leftovers, delete nothing ---
    $leftovers = @(Get-WorkAccount | ForEach-Object { "Work account registration - $_" })
    $leftovers += @(Get-MdmEnrollment | ForEach-Object { "MDM enrollment - $_" })
    foreach ($item in $leftovers) { Write-Status $item 'WARN' }

    if ($DryRun) {
        Write-Status '===== Dry run finished. Nothing was changed. ====='
        exit 0
    }
    if ($leftovers.Count -gt 0) {
        Write-Status "===== Not Entra joined, but $($leftovers.Count) leftover(s) need review =====" 'WARN'
        exit 2
    }
    Write-Status '===== Success: not Entra joined, no leftovers found ====='
    exit 0
}
catch {
    Write-Status "$($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))" 'ERROR'
    Write-Status '===== Failed =====' 'ERROR'
    exit 1
}
```

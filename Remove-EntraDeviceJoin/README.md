# Remove-EntraDeviceJoin

A PowerShell script that removes a device's Microsoft Entra ID (formerly Azure AD) join during endpoint provisioning, then confirms it worked. Built to run as a Datto RMM component before the device joins the Windows domain.

> **Status:** Logic checks are complete. Testing on a Windows VM is pending.

## When to Use It

Run it on a new endpoint that was joined to Entra ID during setup, such as with a test account, and needs to leave before it joins the domain.

1. Set up the local administrator account.
2. **Run this component.**
3. Join the device to the Windows domain.

> [!WARNING]
> Entra accounts can't sign in to the device once it has left. Confirm that a local administrator can sign in first. The script doesn't check this for you.

### What It Doesn't Cover

- **Registered accounts.** A work account added in an app or in Settings is *registered*, not *joined*. The script reports these but doesn't remove them. See [Joined vs. Registered](#joined-vs-registered).
- **MDM enrollments.** Reported, not removed.
- **The device's record in Entra ID.** It may need to be deleted in the Entra admin center. The script logs the DeviceId so you can find it.
- **User profiles.** Nothing under `C:\Users` is touched.
- **Domain-joined devices.** The script refuses to run on them.

## Script Versions

| Script | Description |
|---|---|
| [Remove-EntraDeviceJoin.ps1](Remove-EntraDeviceJoin.ps1) | **Use this one.** Checks the join state, acts only if needed, and confirms the result. |
| [Entra ID Account Removal_Original.ps1](Entra%20ID%20Account%20Removal_Original.ps1) | One of my earliest scripts, generated with ChatGPT. Kept for reference only. It can report success when it failed, and it deletes registry keys it shouldn't. |

## Requirements

- Windows 10 or 11 workstation, not joined to a domain
- Windows PowerShell 5.1
- Runs as SYSTEM (the default for RMM components) or as an elevated administrator
- A working local administrator account

## How It Works

```
Start
  │
  ├─ Not elevated? ─────────────────► Stop, exit 1
  ├─ Can't read the join state? ────► Stop, exit 1
  ├─ Already domain joined? ────────► Stop, exit 1
  │
  ├─ Entra joined?
  │     ├─ No ──► Skip this step
  │     └─ Yes ─► Run dsregcmd /leave, then check every 5 seconds
  │                 └─ Still joined after 90 seconds? ──► Fail, exit 1
  │
  ├─ Look for registered accounts and MDM enrollments
  │     └─ Found any? ──────────────► List them, exit 2
  │
  └─ Done, exit 0
```

## Usage as an RMM Component

1. Create a new PowerShell component in the RMM and paste in `Remove-EntraDeviceJoin.ps1`.
2. Optional: add a variable named `DryRun`.
3. Run it with `DryRun` set to `true` first to see what it would do.
4. Run it again with `DryRun` set to `false`.
5. Check the job output and exit code before joining the domain.

### The `DryRun` Variable

| Value | What happens |
|---|---|
| `true` | Reports what the script would do and changes nothing |
| `false`, blank, or not set | Runs normally |

A dry run exits 0 even if it lists leftovers, so read the output.

### Running It by Hand

Use an elevated PowerShell window:

```powershell
$env:DryRun = 'true'
powershell.exe -ExecutionPolicy Bypass -File .\Remove-EntraDeviceJoin.ps1
$LASTEXITCODE
```

To run it for real, set `$env:DryRun = 'false'` and run it again.

### Example Output

The tenant and IDs below are made up, and any text from `dsregcmd` itself isn't shown.

```text
2027-01-01 09:00:00 [INFO] ===== Entra device join removal starting =====
2027-01-01 09:00:01 [INFO] Before: AzureAdJoined=YES, DomainJoined=NO
2027-01-01 09:00:01 [INFO] Leaving tenant Contoso (<tenant-id>), DeviceId <device-id>
2027-01-01 09:00:03 [INFO] dsregcmd /leave exit code: 0
2027-01-01 09:00:08 [INFO] Confirmed: AzureAdJoined=NO
2027-01-01 09:00:08 [INFO] ===== Success: not Entra joined, no leftovers found =====
```

Real output includes the tenant name, device ID, and any leftover account's sign-in name. Remove those before sharing it.

## Exit Codes

| Code | Meaning | What to do |
|---|---|---|
| **0** | Not Entra joined, and no leftovers found. Also returned by a dry run. | Continue with the domain join |
| **1** | Failed, or refused to run | Read the `[ERROR]` line for the reason |
| **2** | Not Entra joined, but leftovers were found | Review the `[WARN]` lines |

RMM tools usually show any non-zero code as a failed job, so a 2 may look like a failure even though the device isn't Entra joined.

## Joined vs. Registered

These look similar in Windows but are removed in different ways.

| | Entra joined | Entra registered |
|---|---|---|
| **Typical cause** | Work account used during Windows setup | Work account added in an app or in Settings |
| **Belongs to** | The whole device | One user's profile |
| **How to remove it** | This script | Sign in as that user, then **Settings > Accounts > Access work or school > Disconnect** |

To see which one you have, run `dsregcmd /status` as the signed-in user. Look at `AzureAdJoined` and `WorkplaceJoined`.

## Key Design Decisions

- **Check, act, confirm.** The script leaves Entra ID only if the device is joined, and reports success only once the device says it has left.
- **No registry deletion.** The original tried to delete whole registry keys used for MDM enrollment. They don't hold the Entra join, and they include keys that belong to Windows.
- **Provisioning only.** Stopping on domain-joined devices helps prevent running it on an endpoint that's already in use.
- **Report leftovers, don't guess.** A registered account or MDM enrollment isn't expected here, so a person should decide what to do with it.

## Limitations

- **Signed-out users aren't checked** for registered accounts. Only signed-in users' settings are loaded.
- **Not every MDM enrollment is listed.** Only those tied to a user's sign-in name are reported.

## Undoing It

Join the device again from **Settings > Accounts > Access work or school > Connect > Join this device to Microsoft Entra ID**. This may create a second record for the device in Entra ID.

## Testing

The script's decisions were checked in nine simulated scenarios with a stand-in for `dsregcmd`, and PSScriptAnalyzer reports no findings. That doesn't prove how it behaves on Windows.

**VM tests:** _pending_. The full list is in the [Detailed Review](docs/Detailed%20Review.md#windows-vm-tests).

## Development and Review

I generated the original with ChatGPT when I was just getting started with PowerShell. Coming back to it with more experience, I put it through the process I use now:

1. **Review.** I read through it myself, then had GitHub Copilot explain it line by line.
2. **Analyze.** I worked through the findings and my questions with Claude (Anthropic), checking them against how the script runs as SYSTEM and against Microsoft's documentation.
3. **Rewrite.** Claude drafted the new version from the accepted findings.
4. **Lint.** PSScriptAnalyzer checked both versions.

The biggest lesson: the original ran without errors, but it could print "Completed" and return exit code 0 even when the device never left Entra ID.

All 12 findings, with before and after code and lessons learned, are in [docs/Detailed Review.md](docs/Detailed%20Review.md).

## Disclaimer

Test in a lab or on a pilot device before using this in production.

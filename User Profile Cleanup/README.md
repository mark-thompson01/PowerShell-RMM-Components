# Remove-UserProfile

An on-demand PowerShell script that removes a single Windows user profile from a workstation, including both its registry entry and its folder under `C:\Users`. Built to run as an RMM component (built and tested for Datto RMM) against a single endpoint whenever a technician needs to clear out an old or broken profile.

## When to Use It

Run it when a profile needs to go and the account doesn't need its local files anymore:

- Clearing out profiles of **former employees** or users who no longer use the machine
- Rebuilding a **corrupted profile** (Start menu, Outlook, or sign-in problems that follow the profile)
- Freeing up **disk space** on a shared or low-storage workstation
- Preparing a machine to be **reassigned** to a new user

### What It Doesn't Cover

Removing a profile deletes that user's local files and settings on this machine. It is **not** an account or data management tool:

- The user account itself (domain or local) is not deleted or disabled
- Files are permanently deleted, not moved to the Recycle Bin. Back up anything the user needs first
- Redirected folders and OneDrive files stored on a server or in the cloud are not touched
- Leftover files from a partial removal are reported, not cleaned up automatically

## Requirements

- Windows 10 or 11 workstation
- Windows PowerShell 5.1
- Runs as SYSTEM (the default for RMM components)
- The user must be signed out, with no services running under their account

## Usage as an RMM Component

1. Create a new PowerShell component in the RMM and paste in `Remove-UserProfile.ps1`.
2. Add a **String** input variable named `usrUsername`. This is the profile folder name under `C:\Users` (for example, `jsmith`).
3. If the environment uses a local admin account, add its name to the `$protected` list in the script before deploying.
4. Run the `Get-UserProfileSize` component against the endpoint first, with the same username. See [Check the Size First](#check-the-size-first).
5. Run this component as a quick job against the endpoint.
6. Check the job output and exit code to confirm the profile was fully removed.

### The `usrUsername` Variable

The name of the profile to remove, matched against the folder path `C:\Users\<usrUsername>`.

- **Examples:** `jsmith`, `temp.user`
- **Required.** If it's left blank, the script stops with `No username provided` and removes nothing.
- **Must match the folder name exactly.** If Windows created the folder with a suffix (for example, `jsmith.NITEIZE` or `jsmith.000`), use the full folder name.

## Check the Size First

`Get-UserProfileSize.ps1` is a separate, read-only component that reports a profile's path and size before anything is removed. Run it first with the same `usrUsername` value to:

- Confirm the profile exists and the username is correct
- See how much data is about to be deleted
- Decide whether anything should be backed up before removal

It uses the same exit codes (0 for success, 1 for a missing username or profile path) and makes no changes to the machine.

## Exit Codes

| Code | Meaning |
|---|---|
| **0** | Profile removed, and confirmed that both the registry entry and the folder are gone. |
| **1** | Not removed, or only partly removed: no username provided, WMI error, profile not found, special or protected profile, profile still loaded, or files left behind after removal. Check the output for the cause. |

## Key Design Decisions

- **Uses Windows' own profile removal.** The script removes the profile through `Win32_UserProfile` instead of deleting the folder directly. This removes the registry entry and the folder together, and avoids `Remove-Item -Recurse`, which in Windows PowerShell 5.1 can follow the junctions inside a profile and delete files outside it.
- **A missing username stops the script.** Without the check, a blank username would produce a misleading "No profile found" message. The script now reports the real cause.
- **Accurate error messages.** The profile query uses `-ErrorAction Stop` with `try`/`catch`, so a WMI failure reports the real cause instead of being mistaken for a missing profile.
- **Protected accounts are refused.** Windows' `Special` flag only covers system service profiles, which aren't in `C:\Users`. The script also refuses the built-in Administrator (matched by its `-500` SID, even if renamed) and any name on a `$protected` list.
- **Loaded profiles are never removed.** If the profile is in use, the script stops and reports why: the user's sessions (including disconnected RDP sessions), services running as that account, or neither, which suggests a reboot. It deliberately doesn't sign users off automatically, which would lose unsaved work.
- **Success is verified, not assumed.** After removal, the script confirms the profile is no longer registered and the folder is gone. It only reports success when both checks pass.
- **Leftovers are reported, not force-deleted.** If files were locked, the script says what remains and exits 1. Cleanup is left to a technician after a reboot.
- **Size is informational.** The size shown before removal is approximate, since files the script can't read are skipped. Nothing in the script depends on it.

## Leftover Folders After a Partial Removal

If a removal only partly succeeds, Windows can remove the profile's registry entry but leave the folder behind, usually because files were in use. The script reports this and exits 1.

Re-running the script afterward will report `No profile found`, because the profile is no longer registered. To finish the cleanup, reboot the machine, then delete the leftover folder under `C:\Users` manually.

## Testing

*To be completed after VM and pilot testing.*

- [ ] Normal run removes a signed-out profile and confirms both parts are gone (exit 0)
- [ ] Blank `usrUsername` reports "No username provided" (exit 1)
- [ ] Username with no profile reports "No profile found" (exit 1)
- [ ] WMI query failure reports the WMI error (exit 1)
- [ ] Built-in Administrator and names on the `$protected` list are refused (exit 1)
- [ ] Disconnected RDP session is reported for a loaded profile (exit 1)
- [ ] Service running as the user is reported for a loaded profile (exit 1)
- [ ] Locked file leaves the folder behind and is reported (exit 1)
- [ ] `Get-UserProfileSize` reports a size close to the one in the "Removing" line
- [ ] RMM job output and exit codes display as expected

## Development and Review

This script was built with an AI-assisted workflow, with every change reviewed and decided by me:

1. **Generate.** Claude (Anthropic) generated the initial script from a prompt describing the environment and requirements.
2. **Cross-model review.** Microsoft Copilot reviewed the script section by section, flagging what could go wrong at each step.
3. **Verify and research.** Each finding was checked against PowerShell and Windows behavior before acting on it, with Claude used to research and trace edge cases. Some findings led to changes, and some were left as-is with documented reasoning (for example, the accuracy of the size estimate).
4. **Test.** The script was tested in an isolated VM before production use.

Full review findings, including what was changed, what was left as-is, and why, are in the [`docs/`](docs/) folder. Commit history shows the script's progression from the original draft.

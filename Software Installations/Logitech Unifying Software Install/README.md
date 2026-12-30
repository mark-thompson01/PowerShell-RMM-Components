# Logitech Unifying Software - Silent Install

Datto RMM component that silently installs Logitech Unifying Software on Windows endpoints.

## Files in this folder

| File | Purpose |
|------|---------|
| `Install-LogitechUnifying_New.ps1` | **Current install script.** The reviewed version; this is the one to deploy. |
| `LogiUnifyerInstaller_Original.ps1` | The original install script, kept for comparison. It ran in production before the review (see [Review history](#review-history)). |
| `Uninstall-LogitechUnifying.ps1` | Companion uninstall script. Run it once pairing is done (see [How I use it](#how-i-use-it)). |

## How I use it

Unifying Software is only needed to pair a Logitech mouse or keyboard to a Unifying receiver. It doesn't need to stay on the machine once pairing is done, so I treat it as a temporary tool rather than permanent software:

1. **Install:** run this component on the endpoint.
2. **Pair:** pair the user's devices to the receiver, either with the user or for them.
3. **Uninstall:** run the companion uninstall script (`Uninstall-LogitechUnifying.ps1`) to remove it.

Paired devices stay paired after the software is removed, because the pairing is stored on the receiver itself. Keeping the install temporary means less software on endpoints and nothing left behind that needs patching.

## What it does

1. **Pre-check:** exits cleanly if Unifying is already installed (safe to re-run).
2. **Download:** pulls the official installer from Logitech over TLS 1.2.
3. **Signature check:** verifies the installer has a valid Authenticode signature from Logitech before running it as SYSTEM. Anything else is deleted and the script stops.
4. **Install:** runs the installer silently (`/S`) and checks its exit code.
5. **Cleanup:** removes the installer from the temp folder whether the install succeeds or fails.
6. **Verify:** confirms the install via the 64-bit and 32-bit registry uninstall keys.

## Datto RMM setup

| Setting   | Value                         |
|-----------|-------------------------------|
| Component | Applications                  |
| Script    | PowerShell                    |
| Runs as   | SYSTEM                        |
| Variables | None                          |

## Exit codes

| Code | Meaning                                                      |
|------|--------------------------------------------------------------|
| 0    | Installed successfully, or already present                   |
| 1    | Download, signature, install, or verification failure        |

Output is written with `Write-Output` so each step shows in the Datto job's StdOut.

## Notes

- **Pinned version:** Unifying 2.52 is the final release. Logitech has moved on to Logi Options+ and Logi Bolt, so the download URL may eventually be retired. If the download starts failing, that's the first thing to check.
- **Signer match:** the signature check matches `CN=Logitech` in the certificate subject, and the certificate chain must also be trusted. For stricter control, pin the signer certificate's thumbprint instead.

## Review history

This script was originally written before I adopted my multi-model review workflow and ran in production through Datto RMM without issues. That version is preserved as `LogiUnifyerInstaller_Original.ps1`; the reviewed version is `Install-LogitechUnifying_New.ps1`.

**December 2026 - review with Claude** before publishing. Changes from Original to New:

| Change | Why |
|--------|-----|
| Closed the `finally` block right after cleanup | The block was missing its closing brace, which put the verification code inside `finally` |
| Added an "already installed" pre-check | The script previously re-downloaded and reinstalled on every run; now it's idempotent |
| Moved the registry lookup into `Get-UnifyingInstall` | Reused for both the pre-check and the final verification |
| Set `$ProgressPreference = 'SilentlyContinue'` | The progress bar slows downloads significantly in Windows PowerShell 5.1 |
| Tightened the signer match from `Logitech` to `CN=Logitech` | Previously matched "Logitech" anywhere in the certificate subject |
| TLS 1.2 is now added with `-bor` instead of replacing the protocol list | Leaves the existing allowed protocols intact |
| Signature failure output now includes the signer subject | Easier troubleshooting from the Datto job log |
| Added a comment-based help header | Documents purpose, run context, and exit codes in the script itself |

**Copilot review:** _pending_

**VM test:** _pending_

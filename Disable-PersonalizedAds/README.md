# Disable Personalized Ads

A Datto RMM component that turns off personalized ads and Settings app promos on a new Windows PC. It runs once during provisioning, before the user's first sign-in, so new users start with these settings already off.

> **Status:** Logic checks are complete. Testing on a Windows VM is in progress.

## What It Turns Off

| Setting | Who it applies to | How |
|---------|-------------------|-----|
| Advertising ID | Everyone on the PC | Machine policy in `HKLM` |
| Tailored experiences (tips, ads and offers based on diagnostic data) | New users | Default profile |
| Suggested content in the Settings app | New users | Default profile |

Windows copies the Default profile when it creates a new user, so settings placed there carry over to local and domain accounts.

## How It Works

```
Start
  │
  ├─ Default profile missing? ──────► Fail, nothing changed, exit 1
  │
  ├─ Back up the Default profile (first run only)
  │
  ├─ Set the advertising ID policy
  │
  ├─ Load the Default profile, write the settings
  │     └─ Edit failed? ────────────► Log it, unload, exit 1
  │
  ├─ Unload the Default profile (up to 5 tries)
  │     └─ Still loaded? ───────────► Fail, restart needed, exit 1
  │
  └─ Done, exit 0
```

## Datto RMM Setup

1. **Create a new component** in Datto RMM with the script type *PowerShell*.
2. **Paste in** the contents of `Disable-PersonalizedAds.ps1`. There are no variables to set and no files to attach.
3. **Run it on a test device** first.
4. **Add it to your provisioning steps**, before the user signs in for the first time. It can run before or after the domain join.

To run it by hand, use an elevated PowerShell window:

```powershell
powershell.exe -ExecutionPolicy Bypass -File .\Disable-PersonalizedAds.ps1
```

## Expected Output

```text
Default profile backup: C:\Windows\DefaultProfile-NTUSER.bak
Advertising ID policy set.
Default profile settings written.
Done. Advertising ID is off for this PC, and the Default profile is updated for new users.
Profiles that already exist only get the advertising ID policy.
```

| Exit code | Meaning |
|-----------|---------|
| `0` | All settings were written |
| `1` | Something failed. The output shows which step. |

It's safe to run more than once.

## Limitations

- **Existing users only get the advertising ID policy.** The other settings only reach profiles created after the script runs.
- **A domain default profile takes priority.** If your domain has a `Default User` folder in `NETLOGON`, new domain users get that profile instead of the local one.
- **Users see less personalized ads, not fewer.** That's how Windows handles the advertising ID.
- **Windows can change these settings.** The Settings suggestion values aren't documented by Microsoft, and a first sign-in or an update could reset them.
- **Start menu and lock screen suggestions aren't included.**

## Undoing It

Run these from an elevated PowerShell window. The first removes the policy. The second restores the original Default profile for users created afterward.

```powershell
reg.exe delete "HKLM\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo" /v DisabledByGroupPolicy /f
Copy-Item "$env:SystemRoot\DefaultProfile-NTUSER.bak" "$env:SystemDrive\Users\Default\NTUSER.DAT" -Force
```

Users who already received the settings can turn them back on in **Settings > Privacy & security**.

## Development and Review

The original script was drafted with Claude and reviewed line by line with GitHub Copilot. I checked each finding against how the script actually runs before deciding whether to change it. The review led to seven changes, including:

- **Errors can no longer hide each other.** The original could lose the real error if cleanup also failed.
- **The Default profile is backed up** before it's edited.
- **Cleanup retries** instead of giving up after one attempt.

Every finding, the reasoning, before and after code, and the test plan are in [Detailed Review.md](Detailed%20Review.md).

## Disclaimer

Test in a lab or on a pilot device before using this in production.

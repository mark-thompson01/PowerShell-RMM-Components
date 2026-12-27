# Script Review: Set Power Timeouts

This script sets the display and sleep timeouts on a Windows endpoint. It runs as a Datto RMM component.

| Setting | Plugged in (AC) | Battery (DC) |
| --- | --- | --- |
| Turn off display | 120 minutes | 45 minutes |
| Sleep | 240 minutes | 60 minutes |

## Summary

The original script worked, but it reported success even if a command failed. The review fixed that and left the timeout values unchanged.

## Before

```powershell
Write-Output "Setting Power Timeouts..."

# ------------------------
# AC (Plugged in)
# ------------------------
powercfg /change monitor-timeout-ac 120
powercfg /change standby-timeout-ac 240

# ------------------------
# DC (Battery)
# ------------------------
powercfg /change monitor-timeout-dc 45
powercfg /change standby-timeout-dc 60

Write-Output "Power settings applied successfully"

exit 0
```

### Issue: failures were reported as success

`powercfg` is an external program, so PowerShell doesn't stop when it returns an error. The script would still print the success message and `exit 0`, and the RMM job would show as successful even if a setting hadn't been applied.

## After

```powershell
Write-Output "Setting Power Timeouts..."

$settings = @(
    @('monitor-timeout-ac', 120),   # Plugged in
    @('standby-timeout-ac', 240),
    @('monitor-timeout-dc', 45),    # Battery
    @('standby-timeout-dc', 60)
)

foreach ($s in $settings) {
    powercfg /change $s[0] $s[1]
    if ($LASTEXITCODE -ne 0) {
        Write-Output "Failed to set $($s[0])"
        exit 1
    }
}

Write-Output "Power settings applied successfully"
exit 0
```

### What changed

- **Error check:** the script checks `$LASTEXITCODE` after each `powercfg` command.
- **Accurate result:** if a command fails, the script names the setting and stops with `exit 1`. Settings applied before the failure stay in place.
- **One loop:** the settings are in a list, so the error check is written once instead of four times.

## Reviewed and left as is

| Suggestion | Decision |
| --- | --- |
| Detect whether the endpoint supports each setting | Not added. If `powercfg` rejects a setting, the error check reports it. |
| Add handling for Modern Standby | Not added. Modern Standby devices also use display and sleep timeouts. |

## Scope

- The script sets timeout values only. Actual sleep behavior depends on the hardware, which you can check with `powercfg /a`.
- A successful run means `powercfg` accepted the values. Group Policy, Intune, or vendor power tools can still override them.
- Sleeping endpoints may be offline in the RMM. Check the sleep timeouts against overnight patching and maintenance windows.
- The changes apply to the active power plan. If the device switches plans, the timeouts don't carry over.

## Testing

- [ ] **Baseline:** before the first run, record the active plan (`powercfg /getactivescheme`) and its current values (`powercfg /query SCHEME_CURRENT`) so they can be restored.
- [ ] **Success:** run the script, then confirm the values with `powercfg /query SCHEME_CURRENT`. Values are shown in seconds, in hexadecimal (120 minutes is `0x00001c20`).
- [ ] **Failure:** misspell one setting name, then confirm that the script prints `Failed to set` and returns exit code 1.

## Review process

1. I wrote the original script.
2. Claude reviewed it, identified the error-handling issue, and drafted the revision.
3. Microsoft Copilot reviewed the revision.
4. I decided which suggestions to accept.


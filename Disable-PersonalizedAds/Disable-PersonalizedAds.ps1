#Requires -RunAsAdministrator
# Turns off personalized ads and Settings app promos on a new PC.
# Run during provisioning, BEFORE the user's first sign-in, as SYSTEM or elevated.
# Settings go in the Default profile, which Windows copies for each new user.

$ErrorActionPreference = 'Stop'

$hiveFile = "$env:SystemDrive\Users\Default\NTUSER.DAT"
$backup   = "$env:SystemRoot\DefaultProfile-NTUSER.bak"

function Invoke-Reg {
    # PowerShell ignores reg.exe failures, so check the exit code (0 = success).
    # reg.exe's own error text goes to StdErr.
    reg.exe @args | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "reg.exe failed: $args" }
}

# Check and back up the Default profile before changing anything
if (-not (Test-Path $hiveFile)) { throw "Default profile not found: $hiveFile" }

# Keep the first backup, so running the script again can't overwrite the original
if (-not (Test-Path $backup)) { Copy-Item $hiveFile $backup -Force }
Write-Host "Default profile backup: $backup"

# Whole PC: advertising ID off by policy
Invoke-Reg add 'HKLM\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo' /v DisabledByGroupPolicy /t REG_DWORD /d 1 /f
Write-Host 'Advertising ID policy set.'

# New users: edit the Default profile
Invoke-Reg load 'HKU\DefaultUser' $hiveFile
try {
    $base = 'HKU\DefaultUser\Software\Microsoft\Windows\CurrentVersion'

    # Offers based on diagnostic data
    Invoke-Reg add "$base\Privacy" /v TailoredExperiencesWithDiagnosticDataEnabled /t REG_DWORD /d 0 /f

    # Suggested content in the Settings app
    foreach ($id in '338393', '353694', '353696') {
        Invoke-Reg add "$base\ContentDeliveryManager" /v "SubscribedContent-${id}Enabled" /t REG_DWORD /d 0 /f
    }
    Write-Host 'Default profile settings written.'
}
catch {
    # Log this now, because a failed unload below would replace it
    Write-Host "Default profile edit failed: $($_.Exception.Message)"
    throw
}
finally {
    # Retry, because antivirus or another process can briefly hold the file open
    foreach ($attempt in 1..5) {
        reg.exe unload 'HKU\DefaultUser' | Out-Null
        if ($LASTEXITCODE -eq 0) { break }
        Start-Sleep -Seconds 2
    }
    if ($LASTEXITCODE -ne 0) {
        throw 'Default profile is still loaded (HKU\DefaultUser). Restart the PC before anyone new signs in.'
    }
}

Write-Host 'Done. Advertising ID is off for this PC, and the Default profile is updated for new users.'
Write-Host 'Profiles that already exist only get the advertising ID policy.'

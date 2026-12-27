# Turns off personalized ads and Settings app promos on a new PC.
# Run during provisioning, BEFORE the user's first sign-in, as SYSTEM or elevated.
# Settings go in the Default profile, which Windows copies for each new user.

$ErrorActionPreference = 'Stop'

function Invoke-Reg {
    reg.exe @args | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "reg.exe failed: $args" }
}

# Whole PC: advertising ID off by policy
Invoke-Reg add 'HKLM\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo' /v DisabledByGroupPolicy /t REG_DWORD /d 1 /f

# New users: edit the Default profile
Invoke-Reg load 'HKU\DefaultUser' "$env:SystemDrive\Users\Default\NTUSER.DAT"
try {
    $base = 'HKU\DefaultUser\Software\Microsoft\Windows\CurrentVersion'

    # Offers based on diagnostic data
    Invoke-Reg add "$base\Privacy" /v TailoredExperiencesWithDiagnosticDataEnabled /t REG_DWORD /d 0 /f

    # Suggested content in the Settings app
    foreach ($id in '338393', '353694', '353696') {
        Invoke-Reg add "$base\ContentDeliveryManager" /v "SubscribedContent-${id}Enabled" /t REG_DWORD /d 0 /f
    }
}
finally {
    Invoke-Reg unload 'HKU\DefaultUser'
}

Write-Host 'Done. Personalized ads and Settings promos are off for new users.'

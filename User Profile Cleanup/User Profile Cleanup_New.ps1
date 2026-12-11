$user = $env:usrUsername   # Datto component input variable
if ([string]::IsNullOrWhiteSpace($user)) {
    Write-Output "No username provided"
    exit 1
}

try {
    $p = Get-CimInstance Win32_UserProfile -ErrorAction Stop |
         Where-Object { $_.LocalPath -eq "C:\Users\$user" }
}
catch {
    Write-Output "Could not query user profiles (WMI): $($_.Exception.Message)"
    exit 1
}

if (-not $p) {
    Write-Output "No profile found for $user"
    exit 1
}
if ($p.Special) {
    Write-Output "Refusing to remove a special profile"
    exit 1
}

$protected = @('Administrator', 'defaultuser0')
if ($protected -contains $user -or $p.SID -like '*-500') {
    Write-Output "Refusing to remove protected profile: $user"
    exit 1
}

if ($p.Loaded) {
    Write-Output "$user profile is loaded - log them off first"

    # Sessions for this user, including disconnected RDP sessions
    $sessions = quser 2>$null |
        Select-String -Pattern "\b$([regex]::Escape($user))\b"
    if ($sessions) {
        Write-Output "Sessions for ${user}:"
        $sessions | ForEach-Object { Write-Output "  $($_.Line.Trim())" }
    }

    # Services configured to run as this account
    $services = Get-CimInstance Win32_Service -ErrorAction SilentlyContinue |
        Where-Object { $_.StartName -like "*\$user" -or $_.StartName -like "$user@*" }
    if ($services) {
        Write-Output "Services running as ${user}:"
        $services | ForEach-Object { Write-Output "  $($_.Name) ($($_.State))" }
    }

    if (-not $sessions -and -not $services) {
        Write-Output "No session or service found - another process may be holding the profile. A reboot usually clears it."
    }
    exit 1
}

$size = (
    Get-ChildItem $p.LocalPath -Recurse -Force -ErrorAction SilentlyContinue |
    Measure-Object Length -Sum
).Sum / 1GB
Write-Output ("Removing {0} ({1:N1} GB)" -f $p.LocalPath, $size)

$sid  = $p.SID
$path = $p.LocalPath

try {
    $p | Remove-CimInstance -ErrorAction Stop
}
catch {
    Write-Output "Removal failed: $($_.Exception.Message)"
}

# Confirm both halves are gone
$regLeft  = Get-CimInstance Win32_UserProfile -Filter "SID='$sid'" -ErrorAction SilentlyContinue
$fileLeft = Test-Path -LiteralPath $path

if ($regLeft -or $fileLeft) {
    if ($regLeft)  { Write-Output "Profile is still registered for $user" }
    if ($fileLeft) { Write-Output "Profile folder still exists: $path - files may be in use. Reboot and check again." }
    exit 1
}

$cDrive = Get-PSDrive -Name C | Select-Object -First 1
$freeSpaceGB = [Math]::Round(($cDrive.Free / 1GB), 1)

Write-Output "Done. Free on C: $freeSpaceGB GB"
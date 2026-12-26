# Sets display and sleep timeouts from Datto RMM component variables.
# All values are whole minutes, 0-1440. 0 means never.

$settings = @(
    @('monitor-timeout-ac', 'MonitorTimeoutAC', $env:MonitorTimeoutAC),   # Plugged in
    @('standby-timeout-ac', 'StandbyTimeoutAC', $env:StandbyTimeoutAC),
    @('monitor-timeout-dc', 'MonitorTimeoutDC', $env:MonitorTimeoutDC),   # Battery
    @('standby-timeout-dc', 'StandbyTimeoutDC', $env:StandbyTimeoutDC)
)


# Check every value before changing anything
$invalid = $false
foreach ($s in $settings) {
    if ($s[2] -notmatch '^[0-9]{1,4}$' -or [int]$s[2] -gt 1440) {
        Write-Output "Invalid value for $($s[1]): '$($s[2])'. Enter whole minutes from 0 to 1440."
        $invalid = $true
    }
}
if ($invalid) {
    Write-Output "No changes made"
    exit 1
}

# Apply the settings
foreach ($s in $settings) {
    powercfg /change $s[0] $s[2]
    if ($LASTEXITCODE -ne 0) {
        Write-Output "Failed to set $($s[0])"
        exit 1
    }
    Write-Output "$($s[0]) = $($s[2]) minutes"
}

Write-Output "Power settings applied successfully"
exit 0




    

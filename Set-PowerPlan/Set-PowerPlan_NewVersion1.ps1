Write-Output "Setting Power Timeouts..."

$settings = @(
    @('monitor-timeout-ac', 120),
    @('standby-timeout-ac', 240),
    @('monitor-timeout-dc', 45),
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

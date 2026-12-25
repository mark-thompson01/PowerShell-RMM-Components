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
Write-Output "===== Azure AD Removal Script Starting"

# Step 1: Check current status
Write-Output "`n[1] Checking Azure AD Join Status..."
dsregcmd /status

# Step 2: Leave Azure AD
Write-Output "`n[2] Attempting to leave Azure AD..."
dsregcmd /leave

Start-Sleep -Seconds 10

# Step 3: Cleanup leftover enrollment artifacts
Write-Output "`n[3] Cleaning up enrollment registry keys..."

$paths = @(
    "HKLM:\SOFTWARE\Microsoft\Enrollments",
    "HKLM:\SOFTWARE\Microsoft\Enrollments\Status",
    "HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Accounts",
    "HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Logger"
)

foreach ($path in $paths) {
    if (Test-Path $path) {
        try {
            Remove-Item -Path $path -Recurse -Force -ErrorAction Stop
            Write-Output "Removed: $path"
        } catch {
            Write-Output "Failed to remove: $path"
        }
    } else {
        Write-Output "Not found: $path"
    }
}

# Step 4: Verify status again
Write-Output "`n[4] Verifying Azure AD status after removal..."
dsregcmd /status

Write-Output "`n===== Azure AD Removal Script Completed"
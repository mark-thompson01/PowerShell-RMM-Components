#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess)]
param(
    [int]$TempFileAgeDays = 7,
    [switch]$Repair,
    [string]$LogDir = "$env:ProgramData\PCMaintenance"
)


# --- Setup ---
New-Item $LogDir -ItemType Directory -Force -WhatIf:$false | Out-Null
$log = Join-Path $LogDir "Maintenance_$(Get-Date -f yyyyMMdd_HHmmss).log"
Start-Transcript -Path $log -WhatIf:$false | Out-Null
$issues = @()

try {
    # --- Health checks (read-only) ---
    $os = Get-CimInstance Win32_OperatingSystem
    $c  = Get-Volume -DriveLetter C
    $freePct = [math]::Round($c.SizeRemaining / $c.Size * 100, 1)
    $uptime = (Get-Date) - $os.LastBootUpTime
    $badDisks = Get-PhysicalDisk | Where-Object HealthStatus -ne 'Healthy'
    $rebootPending = Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'
    
    if ($freePct -lt 15)        { $issues += "Low disk space: $freePct% free" }
    if ($uptime.Days -gt 14)    { $issues += "Up for $($uptime.Days) days" }
    if ($badDisks)              { $issues += "Drive health warning" }
    if ($rebootPending)         { $issues += "Reboot pending" }

    # --- Cleanup ---
    $cutoff = (Get-Date).AddDays(-$TempFileAgeDays)
    Get-ChildItem $env:TEMP, "$env:windir\Temp" -Recurse -File -Force -ErrorAction SilentlyContinue |
        Where-Object LastWriteTime -lt $cutoff |
        Remove-Item -Force -ErrorAction SilentlyContinue

    # --- Repair (Opt-in, slow) ---

    if ($Repair -and $PSCmdlet.ShouldProcess('Windows image', 'DISM and SFC repair')) {
       DISM.exe /Online /Cleanup-Image /RestoreHealth
       if ($LASTEXITCODE -notin 0, 3010) { $issues += "DISM failed: $LASTEXITCODE" }
       sfc.exe /scannow
       if ($LASTEXITCODE -ne 0) { $issues += "SFC returned $LASTEXITCODE" }
    }


    # --- Optimize ---
    Optimize-Volume -DriveLetter C
}
catch { $issues += "Script error: $($_.Exception.Message)" }
finally {
    # --- Report ---
    if ($issues) { $issues | ForEach-Object { Write-Warning $_ } }
    else { Write-Output 'No issues found.' }
    Stop-Transcript | Out-Null
}

exit [int]($issues.Count -gt 0)




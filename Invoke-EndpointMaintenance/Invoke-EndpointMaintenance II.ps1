<#
.SYNOPSIS
    Checks a Windows endpoint's health and removes old system temp files.
    Can also repair Windows (DISM and SFC) and optimize drive C.

.NOTES
    Settings can be passed as parameters or set as Datto RMM component variables:
      TempFileAgeDays  Delete temp files older than this many days (1-365, default 7)
      Repair           true = run DISM and SFC
      Optimize         true = optimize drive C
      DryRun           true = report what would happen without changing anything

    Exit codes:
      0 = Finished, nothing to report
      1 = Something failed
      2 = Finished, but the endpoint needs attention
#>
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [string]$TempFileAgeDays = $(if ($env:TempFileAgeDays) { $env:TempFileAgeDays } else { '7' }),
    [switch]$Repair   = ($env:Repair -eq 'true'),
    [switch]$Optimize = ($env:Optimize -eq 'true'),
    [switch]$DryRun   = ($env:DryRun -eq 'true'),
    [string]$LogDir   = "$env:ProgramData\PCMaintenance"
)

$ErrorActionPreference = 'Stop'
$issues   = @()   # The endpoint needs attention
$failures = @()   # Something in this script failed
$logging  = $false

# --- Logging ---
# A missing log file is worth reporting, but it shouldn't stop the maintenance.
try {
    New-Item $LogDir -ItemType Directory -Force | Out-Null
    Start-Transcript -Path (Join-Path $LogDir "Maintenance_$(Get-Date -Format yyyyMMdd_HHmmss).log") | Out-Null
    $logging = $true
}
catch { $issues += "No log file was created: $($_.Exception.Message)" }

try {
    # --- Check settings before doing anything ---
    if ($TempFileAgeDays -notmatch '^\d{1,3}$' -or [int]$TempFileAgeDays -lt 1 -or [int]$TempFileAgeDays -gt 365) {
        throw "TempFileAgeDays must be a whole number from 1 to 365. Got '$TempFileAgeDays'."
    }
    if ($DryRun) { Write-Output 'DRY RUN: nothing will be deleted, repaired, or optimized.' }

    # --- Health checks (read-only) ---
    # Storage commands need their own -ErrorAction. They ignore $ErrorActionPreference set in a script.
    $os = Get-CimInstance Win32_OperatingSystem
    $c  = Get-Volume -DriveLetter C -ErrorAction Stop
    $freePct       = [math]::Round($c.SizeRemaining / $c.Size * 100, 1)
    $uptime        = (Get-Date) - $os.LastBootUpTime
    $badDisks      = Get-PhysicalDisk -ErrorAction Stop | Where-Object HealthStatus -ne 'Healthy'
    $rebootPending = Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'

    Write-Output "Health: C: $freePct% free, up $($uptime.Days) days, restart pending: $rebootPending"
    if ($freePct -lt 15)     { $issues += "Low disk space: $freePct% free" }
    if ($uptime.Days -gt 14) { $issues += "Up for $($uptime.Days) days" }
    if ($badDisks)           { $issues += 'Drive health warning' }
    if ($rebootPending)      { $issues += 'Restart pending' }

    # --- Cleanup ---
    # Both dates must be old. Extracted files can keep an old modified date even when they're new here.
    $cutoff   = (Get-Date).AddDays(-[int]$TempFileAgeDays)
    $oldFiles = @(Get-ChildItem "$env:windir\Temp" -Recurse -File -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt $cutoff -and $_.CreationTime -lt $cutoff })

    if ($DryRun) {
        Write-Output "DRY RUN: would delete $($oldFiles.Count) temp files older than $TempFileAgeDays days."
    }
    else {
        $deleted = 0
        $freed   = 0
        foreach ($file in $oldFiles) {
            try {
                Remove-Item -LiteralPath $file.FullName -Force
                $deleted++
                $freed += $file.Length
            }
            catch { Write-Output "Skipped: $($file.FullName) ($($_.Exception.Message))" }
        }
        Write-Output ('Cleanup: deleted {0} of {1} old temp files ({2:N1} MB).' -f $deleted, $oldFiles.Count, ($freed / 1MB))

        # Keep this script's 10 newest logs.
        Get-ChildItem $LogDir -Filter 'Maintenance_*.log' -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending |
            Select-Object -Skip 10 |
            Remove-Item -Force -ErrorAction SilentlyContinue
    }

    # --- Repair (opt-in, slow) ---
    if ($Repair -and $DryRun) {
        Write-Output 'DRY RUN: would run DISM and SFC.'
    }
    elseif ($Repair) {
        DISM.exe /Online /Cleanup-Image /RestoreHealth |
            Where-Object { $_ -match '\S' -and $_ -notmatch '\d%' }
        if ($LASTEXITCODE -eq 3010)   { $issues   += 'DISM finished. Restart to complete the repair.' }
        elseif ($LASTEXITCODE -ne 0)  { $failures += 'DISM failed: 0x{0:X8}' -f $LASTEXITCODE }

        # SFC's exit codes aren't reliable, so read its result message instead.
        sfc.exe /scannow |
            ForEach-Object { "$_" -replace "`0", '' } |
            Where-Object { $_ -match '\S' -and $_ -notmatch '\d%' } |
            Tee-Object -Variable sfcLines
        $sfcText = $sfcLines -join ' '
        if ($sfcText -match 'successfully repaired')    { $issues   += 'SFC repaired corrupt files. Restart to finish.' }
        elseif ($sfcText -match 'repair pending')       { $failures += 'SFC could not run until the endpoint restarts.' }
        elseif ($sfcText -notmatch 'did not find any')  { $failures += 'SFC did not report a clean result. See C:\Windows\Logs\CBS\CBS.log.' }
    }

    # --- Optimize (opt-in) ---
    if ($Optimize -and $DryRun) {
        Write-Output 'DRY RUN: would optimize drive C.'
    }
    elseif ($Optimize) {
        Optimize-Volume -DriveLetter C -ErrorAction Stop
        Write-Output 'Optimize: drive C finished.'
    }
}
catch { $failures += "Line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" }

# --- Report ---
$issues   | ForEach-Object { Write-Output "[ATTENTION] $_" }
$failures | ForEach-Object { Write-Output "[FAILED] $_" }
if (-not $issues -and -not $failures) { Write-Output 'Finished. No issues found.' }
if ($logging) { Stop-Transcript | Out-Null }

if ($failures) { exit 1 }
if ($issues)   { exit 2 }
exit 0
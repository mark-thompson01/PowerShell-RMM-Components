$LogFolder = "C:\ProgramData\CompanyName\Logs"
$RebootUdf = $env:RebootUDF

if (-not (Test-Path $LogFolder)) {
    New-Item -Path $LogFolder -ItemType Directory -Force | Out-Null
}

$KeepCount = 10

Get-ChildItem -Path $LogFolder -Filter "Health_*.log" -File |
    Sort-Object LastWriteTime -Descending |
    Select-Object -Skip $KeepCount |
    Remove-Item -Force -ErrorAction SilentlyContinue

$TimeStamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
$LogFile = Join-Path $LogFolder "Health_$TimeStamp.log"

New-Item -Path $LogFile -ItemType File -Force | Out-Null

function Write-Log {
    param (
        [string]$Message
    )

    $Line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - $Message"
    Add-Content -Path $LogFile -Value $Line
    Write-Output $Line
}

Write-Log "=================================================="
Write-Log "System Health Check Started"
Write-Log "Computer: $env:COMPUTERNAME"
Write-Log "=================================================="


# DISM
Write-Log ""
Write-Log "Starting DISM RestoreHealth..."
Write-Log "--- DISM Output Start ---"

$ProgressPattern = '^\s*(\[[=\s]*\d+(\.\d+)?%[=\s]*\]\s*)+$'

DISM.exe /Online /Cleanup-Image /RestoreHealth 2>&1 |
    Where-Object { ("$_".Trim() -ne "") -and ("$_" -notmatch $ProgressPattern) } |
    ForEach-Object {
        Add-Content -Path $LogFile -Value $_
        Write-Output $_
    }

$DismExitCode = $LASTEXITCODE

Write-Log "--- DISM Output End ---"

$DismFailed = ($DismExitCode -ne 0) -and ($DismExitCode -ne 3010)

if ($DismExitCode -eq 3010) {
    Write-Log "DISM result: Repairs completed. A reboot is required to finish."
}
elseif ($DismFailed) {
    $DismHex = '0x{0:X8}' -f $DismExitCode
    Write-Log "[WARNING] DISM returned exit code $DismExitCode ($DismHex)"

    switch ($DismHex) {
        '0x800F081F' { Write-Log "[WARNING] Repair source files not found. Endpoint may not be able to reach Windows Update." }
        '0x800F0954' { Write-Log "[WARNING] DISM could not use Windows Update. Endpoint may be pointed at WSUS without repair content." }
        '0x800F0906' { Write-Log "[WARNING] Repair files could not be downloaded. Check network or proxy access." }
    }
}

Write-Log "DISM completed with exit code $DismExitCode"

# SFC
Write-Log ""
Write-Log "Starting SFC Scan..."
Write-Log "--- SFC Output Start ---"

$SfcProgressPattern = '^\s*(Verification\s+\d+%\s+complete\.?\s*)+$'
$SfcLines = [System.Collections.Generic.List[string]]::new()

SFC.exe /Scannow 2>&1 |
    ForEach-Object { "$_" -replace "`0", "" } |
    Where-Object { ($_.Trim() -ne "") -and ($_ -notmatch $SfcProgressPattern) } |
    ForEach-Object {
        $SfcLines.Add($_)
        Add-Content -Path $LogFile -Value $_
        Write-Output $_
    }

$SfcExitCode = $LASTEXITCODE

Write-Log "--- SFC Output End ---"

$SfcText = $SfcLines -join " "

if ($SfcText -match "did not find any integrity violations") {
    $SfcStatus = "Clean"
}
elseif ($SfcText -match "found corrupt files and successfully repaired them") {
    $SfcStatus = "Repaired"
}
elseif ($SfcText -match "system repair pending") {
    $SfcStatus = "RebootPending"
}
elseif ($SfcText -match "unable to fix some of them") {
    $SfcStatus = "RepairFailed"
}
else {
    $SfcStatus = "Unknown"
}

switch ($SfcStatus) {
    "Clean" {
        $SfcFailed = $false
        Write-Log "SFC result: No integrity violations found."
    }
    "Repaired" {
        $SfcFailed = $false
        Write-Log "SFC result: Corrupt files were found and repaired. A reboot is recommended to finish replacing files."
    }
    "RebootPending" {
        $SfcFailed = $true
        Write-Log "[WARNING] SFC did not run because a system repair is pending. Reboot the device and run this check again."
    }
    "RepairFailed" {
        $SfcFailed = $true
        Write-Log "[WARNING] SFC found corrupt files but could not repair some of them. Details are in C:\Windows\Logs\CBS\CBS.log."
    }
    default {
        $SfcFailed = ($SfcExitCode -ne 0)
        Write-Log "[WARNING] SFC result message not recognized. Using exit code $SfcExitCode to decide the result."
    }
}

Write-Log "SFC completed with exit code $SfcExitCode (status: $SfcStatus)"

# Final status
$RebootRequired = ($DismExitCode -eq 3010) -or ($SfcStatus -in "Repaired", "RebootPending")

if ($DismFailed -or $SfcFailed) {
    $Result = "FAILED"
    Write-Log "[FAILED] One or more health checks reported errors."
}
else {
    $Result = "PASSED"
    Write-Log "[PASSED] All health checks completed successfully."
}

if ($RebootRequired) {
    Write-Log "[ACTION] Reboot this device to finish repairs."
}

if ($RebootUdf) {
    if ($RebootUdf -match '^\d+$') {
        $UdfName = "Custom$RebootUdf"
        $UdfTag = "Reboot required: Health check"

        try {
            if ($RebootRequired) {
                Set-ItemProperty -Path 'HKLM:\SOFTWARE\CentraStage' -Name $UdfName -Value "$UdfTag ($(Get-Date -Format 'yyyy-MM-dd'))" -ErrorAction Stop
                Write-Log "Reboot flag written to UDF $RebootUdf."
            }
            else {
                $CurrentValue = (Get-ItemProperty -Path 'HKLM:\SOFTWARE\CentraStage' -Name $UdfName -ErrorAction SilentlyContinue).$UdfName
                if ($CurrentValue -like "$UdfTag*") {
                    Set-ItemProperty -Path 'HKLM:\SOFTWARE\CentraStage' -Name $UdfName -Value "" -ErrorAction Stop
                    Write-Log "Cleared an earlier reboot flag from UDF $RebootUdf."
                }
            }
        }
        catch {
            Write-Log "[WARNING] Could not update UDF $RebootUdf : $($_.Exception.Message)"
        }
    }
    else {
        Write-Log "[WARNING] RebootUDF '$RebootUdf' is not a number. Skipping UDF update."
    }
}

# Summary
Write-Log ""
Write-Log "================ SUMMARY ================"
Write-Log "Overall Result: $Result"
Write-Log "Reboot Required: $(if ($RebootRequired) { 'Yes' } else { 'No' })"
Write-Log "DISM Exit Code: $DismExitCode"
Write-Log "SFC Exit Code: $SfcExitCode"
Write-Log "SFC Status: $SfcStatus"
Write-Log "Log saved to: $LogFile"
Write-Log "========================================="

if ($Result -eq "FAILED") {
    exit 1
}

exit 0

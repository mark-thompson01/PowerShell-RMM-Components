<#
.SYNOPSIS
    Local EXE Installer - silently installs an application from an .exe
    bundled with a Datto RMM component.

.DESCRIPTION
    1. Checks the 64-bit and 32-bit Uninstall keys to see if the app is already installed.
    2. Confirms the installer file exists in the component's working folder.
    3. Runs the installer silently and waits for it to finish.
    4. Interprets the exit code (0 = success, 3010/1641 = success, reboot required).
    5. Verifies the app now appears in the registry.

    Everything is written to the console (shown in Datto's StdOut/StdErr) AND to a
    script log on the device, so you have a record even after the job output expires.

.NOTES
    Datto RMM component variables (Component > Variables, all type "String"):

      AppName        DisplayName as shown in Programs and Features.
                     Wildcards allowed, e.g. "7-Zip*"
      InstallerFile  File name of the .exe attached to the component,
                     e.g. "7z2408-x64.exe"
      InstallArgs    Silent switches for this installer, e.g. "/S"
                     Put {LogFile} anywhere the installer accepts a log path and
                     the script will substitute the real path.

    Datto passes component variables to the script as environment variables
    ($env:AppName, $env:InstallerFile, $env:InstallArgs). Files attached to the
    component are placed in the script's working directory ($PWD).

    Example InstallArgs for an InstallShield-wrapped MSI:
      /S /v"/qn ALLUSERS=1 REBOOT=ReallySuppress /L*v {LogFile}"
#>

# ------------------------------------------------------------------
# Configuration
# Datto variables take priority; the fallback values let you test locally.
# ------------------------------------------------------------------
$appName       = if ($env:AppName)       { $env:AppName }       else { "Your App Name" }
$installerFile = if ($env:InstallerFile) { $env:InstallerFile } else { "YourApp-Setup.exe" }
$installArgs   = if ($env:InstallArgs)   { $env:InstallArgs }   else { "/S" }

$safeName = $appName -replace '[^\w\-]', ''
if (-not $safeName) { $safeName = "App" }

$logDir       = "$env:WINDIR\Temp"
$scriptLog    = Join-Path $logDir "$safeName-Script.log"   # what this script did
$installerLog = Join-Path $logDir "$safeName-Install.log"  # what the installer did (if it supports logging)
$installer    = Join-Path $PWD $installerFile

# ------------------------------------------------------------------
# Helpers
# ------------------------------------------------------------------
function Write-Log {
    param(
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet('INFO', 'WARN', 'ERROR')][string]$Level = 'INFO'
    )
    $line = "[{0}] [{1}] {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message

    # Console: errors go to StdErr so they land in Datto's StdErr pane
    if ($Level -eq 'ERROR') { [Console]::Error.WriteLine($line) }
    else                    { Write-Output $line }

    # File: persistent record on the device
    Add-Content -Path $scriptLog -Value $line -ErrorAction SilentlyContinue
}

function Get-InstalledApp {
    param([string]$Name)
    $uninstallPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )
    Get-ItemProperty $uninstallPaths -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -like $Name }
}

# ------------------------------------------------------------------
# Main
# ------------------------------------------------------------------
Write-Log "===== Local EXE Installer started ====="
Write-Log "App: $appName | Installer: $installerFile | Running as: $env:USERNAME on $env:COMPUTERNAME"

# 1. Already installed?
$installed = Get-InstalledApp -Name $appName
if ($installed) {
    Write-Log "$appName already installed (version $($installed[0].DisplayVersion)). Skipping."
    exit 0
}

# 2. Installer present?
if (-not (Test-Path $installer)) {
    Write-Log "Installer not found: $installer. Is the .exe attached to the component and InstallerFile spelled correctly?" -Level ERROR
    exit 1
}

# 3. Run the installer
$finalArgs = $installArgs.Replace('{LogFile}', $installerLog)
Write-Log "$appName not found. Installing..."
Write-Log "Command: `"$installer`" $finalArgs"

$startParams = @{
    FilePath    = $installer
    Wait        = $true
    PassThru    = $true
    ErrorAction = 'Stop'
}
if ($finalArgs) { $startParams.ArgumentList = $finalArgs }

try {
    $proc = Start-Process @startParams
}
catch {
    Write-Log "Failed to launch installer: $($_.Exception.Message)" -Level ERROR
    exit 1
}

# 4. Interpret the exit code
$code = $proc.ExitCode
if ($code -eq 0) {
    Write-Log "Installer finished successfully (exit code 0)."
}
elseif ($code -in 3010, 1641) {
    Write-Log "Installer succeeded but a reboot is required (exit code $code)." -Level WARN
}
else {
    Write-Log "Installer failed with exit code $code." -Level ERROR

    # Surface the end of the installer's own log so you don't have to remote in to read it
    if (Test-Path $installerLog) {
        Write-Log "Last 20 lines of $installerLog :" -Level ERROR
        Get-Content $installerLog -Tail 20 | ForEach-Object { [Console]::Error.WriteLine("    $_") }
    }
    exit $code
}

# 5. Verify
$installed = Get-InstalledApp -Name $appName
if ($installed) {
    Write-Log "Verified: $appName version $($installed[0].DisplayVersion) is installed."
}
else {
    Write-Log "Installer reported success, but no Uninstall entry matches '$appName'. Check that AppName matches the DisplayName exactly, or use a wildcard." -Level WARN
}

Write-Log "Script log: $scriptLog"
Write-Log "===== Local EXE Installer finished ====="
exit 0
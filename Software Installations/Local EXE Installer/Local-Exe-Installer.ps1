<#
.SYNOPSIS
    Local EXE Installer - silently installs an application from an .exe
    bundled with a Datto RMM component.

.DESCRIPTION
    1. Checks whether the app is already installed (registry Uninstall keys, or a
       file path you specify), and optionally whether it meets a minimum version.
    2. Confirms the installer file exists in the component's package folder.
    3. Runs the installer silently and waits for it to finish.
    4. Interprets the exit code (0 = success, 3010/1641 = success, reboot required).
    5. Verifies the app is now detected (and meets the minimum version, if set).
       If it isn't, the job FAILS (exit 1) so a silent non-install doesn't show as
       a green checkmark in Datto.
    6. If a reboot is required, says so clearly and can flag it in a Datto UDF.

    Everything is written to the console (shown in Datto's StdOut/StdErr) AND to a
    script log on the device, so you have a record even after the job output expires.

.NOTES
    Datto RMM component variables (Component > Variables, all type "String"):

      Required
      AppName         DisplayName as shown in Programs and Features.
                      Wildcards allowed, e.g. "7-Zip*". Keep it specific enough
                      to match only the intended app.
      InstallerFile   File name of the .exe attached to the component,
                      e.g. "7z2408-x64.exe"
      InstallArgs     Silent switches for this installer, e.g. "/S"
                      Put {LogFile} anywhere the installer accepts a log path and
                      the script will substitute the real path.

      Optional
      MinimumVersion  e.g. "24.08". If the installed version is older, the script
                      installs over it instead of skipping, and fails if the
                      version is still too old afterward.
      DetectionPath   A file that only exists once the app is installed, e.g.
                      "%ProgramFiles%\7-Zip\7z.exe". Use this for apps that don't
                      create an Uninstall registry entry. When set, it replaces the
                      registry check, and the file's version is used for
                      MinimumVersion. Environment variables are expanded.
      RebootUDF       Datto UDF number (e.g. "5"). If the installer reports a reboot
                      is required, the script writes a note to that UDF so you can
                      filter or report on devices waiting for a reboot.

    Datto passes component variables to the script as environment variables
    ($env:AppName, $env:InstallerFile, etc.). Files attached to the component are
    placed in the same package folder as the script, which the script resolves
    with $PSScriptRoot (falling back to $PWD).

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

# Optional
$minimumVersion = $env:MinimumVersion
$detectionPath  = if ($env:DetectionPath) { [Environment]::ExpandEnvironmentVariables($env:DetectionPath) } else { $null }
$rebootUdf      = $env:RebootUDF

$safeName = $appName -replace '[^\w\-]', ''
if (-not $safeName) { $safeName = "App" }

$logDir       = "$env:WINDIR\Temp"
$scriptLog    = Join-Path $logDir "$safeName-Script.log"   # what this script did
$installerLog = Join-Path $logDir "$safeName-Install.log"  # what the installer did (if it supports logging)

# Resolve the installer relative to the script's own folder. Under Datto this is the
# component package folder; locally it's wherever the .ps1 lives. Falls back to $PWD
# if the code is run as a command instead of a .ps1 file ($PSScriptRoot is empty then).
$scriptDir    = if ($PSScriptRoot) { $PSScriptRoot } else { $PWD.Path }
$installer    = Join-Path $scriptDir $installerFile

# Filled in by Get-InstalledApp; reported by Write-RegistryErrors
$script:registryErrors = @()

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
    $regErrors = $null
    $entries = Get-ItemProperty $uninstallPaths -ErrorAction SilentlyContinue -ErrorVariable regErrors |
        Where-Object { $_.DisplayName -like $Name }

    # A missing path is expected (e.g. no WOW6432Node on 32-bit Windows). Anything else
    # is a real read problem, so keep it for the main script to report. (Not logged here,
    # because Write-Log output inside this function would mix into its return value.)
    $script:registryErrors = @($regErrors | Where-Object { $_.CategoryInfo.Category -ne 'ObjectNotFound' })

    $entries
}

function Write-RegistryErrors {
    foreach ($err in $script:registryErrors) {
        Write-Log "Registry read error during detection: $($err.Exception.Message)" -Level WARN
    }
}

# Pulls a version number out of text like "24.08", "1.2.3.4" or "5.1 (x64)".
# Returns a [version] object, or $null if no version can be read.
function ConvertTo-Version {
    param([string]$Text)
    if ($Text -match '\d+(\.\d+){0,3}') {
        $v = $Matches[0]
        if ($v -notmatch '\.') { $v += '.0' }   # [version] needs at least major.minor
        try { return [version]$v } catch { return $null }
    }
    return $null
}

# Returns an object describing what was detected, or $null if nothing was.
# Uses DetectionPath when set; otherwise the registry Uninstall keys.
function Test-AppInstalled {
    if ($detectionPath) {
        if (-not (Test-Path $detectionPath)) { return $null }
        $item    = Get-Item $detectionPath
        $verText = $null
        if ($item.VersionInfo) {
            $verText = if ($item.VersionInfo.FileVersion) { $item.VersionInfo.FileVersion } else { $item.VersionInfo.ProductVersion }
        }
        return [pscustomobject]@{
            Name     = $detectionPath
            Version  = if ($verText) { $verText } else { 'unknown' }
            Count    = 1
            AllNames = $detectionPath
        }
    }

    $entries = @(Get-InstalledApp -Name $appName)
    if ($entries.Count -eq 0) { return $null }
    return [pscustomobject]@{
        Name     = $entries[0].DisplayName
        Version  = if ($entries[0].DisplayVersion) { $entries[0].DisplayVersion } else { 'unknown' }
        Count    = $entries.Count
        AllNames = ($entries.DisplayName -join '; ')
    }
}

# $true = meets MinimumVersion (or none set), $false = too old, $null = version unreadable
function Test-VersionOk {
    param($Found)
    if (-not $minVersionObj) { return $true }
    $installedVersion = ConvertTo-Version $Found.Version
    if (-not $installedVersion) { return $null }
    return ($installedVersion -ge $minVersionObj)
}

# ------------------------------------------------------------------
# Main
# ------------------------------------------------------------------
Write-Log "===== Local EXE Installer started ====="
Write-Log "App: $appName | Installer: $installerFile | Running as: $env:USERNAME on $env:COMPUTERNAME"
if ($detectionPath) { Write-Log "Detection method: file path ($detectionPath)" }
else                { Write-Log "Detection method: registry Uninstall keys (DisplayName -like '$appName')" }

# Validate MinimumVersion up front - a typo here should stop the job, not be ignored
$minVersionObj = $null
if ($minimumVersion) {
    $minVersionObj = ConvertTo-Version $minimumVersion
    if (-not $minVersionObj) {
        Write-Log "MinimumVersion '$minimumVersion' isn't a valid version number (expected something like 24.08 or 1.2.3)." -Level ERROR
        exit 1
    }
    Write-Log "Minimum version required: $minVersionObj"
}

# 1. Already installed?
$found = Test-AppInstalled
Write-RegistryErrors

if ($found) {
    if ($found.Count -gt 1) {
        Write-Log "$($found.Count) Uninstall entries match '$appName': $($found.AllNames). Using '$($found.Name)'. Make AppName more specific if this isn't the intended app." -Level WARN
    }

    $versionOk = Test-VersionOk $found
    if ($versionOk -eq $true) {
        Write-Log "$appName already installed ($($found.Name), version $($found.Version)). Skipping."
        exit 0
    }
    elseif ($versionOk -eq $false) {
        Write-Log "Installed version $($found.Version) is older than MinimumVersion $minVersionObj. Installing update..."
    }
    else {
        Write-Log "Found $($found.Name) but couldn't read its version ('$($found.Version)'), so it can't be confirmed against MinimumVersion $minVersionObj. Installing." -Level WARN
    }
}
else {
    Write-Log "$appName not found."
}

# 2. Installer present?
if (-not (Test-Path $installer)) {
    Write-Log "Installer not found: $installer. Is the .exe attached to the component and InstallerFile spelled correctly?" -Level ERROR
    exit 1
}

# 3. Run the installer
$finalArgs = $installArgs.Replace('{LogFile}', $installerLog)
Write-Log "Installing $appName..."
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
$rebootRequired = $false

if ($code -eq 0) {
    Write-Log "Installer finished successfully (exit code 0)."
}
elseif ($code -in 3010, 1641) {
    $rebootRequired = $true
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

# 5. Verify - a "successful" install that can't be detected is treated as a failure
$found = Test-AppInstalled
Write-RegistryErrors

if (-not $found) {
    if ($detectionPath) {
        Write-Log "Installer exited with code $code, but $detectionPath does not exist. Treating as a failed install." -Level ERROR
    }
    else {
        Write-Log "Installer exited with code $code, but no Uninstall entry matches '$appName'. Treating as a failed install. If this app doesn't register in Programs and Features, set DetectionPath; otherwise check AppName against the exact DisplayName." -Level ERROR
        if ($script:registryErrors.Count -gt 0) {
            Write-Log "Registry read errors were logged above, so the detection itself may have failed rather than the install." -Level ERROR
        }
    }
    exit 1
}

$versionOk = Test-VersionOk $found
if ($versionOk -eq $false) {
    Write-Log "Installer exited with code $code, but the installed version is $($found.Version), still below MinimumVersion $minVersionObj. The install didn't upgrade the app." -Level ERROR
    exit 1
}
elseif ($null -eq $versionOk) {
    Write-Log "Couldn't read the installed version ('$($found.Version)') to confirm MinimumVersion $minVersionObj." -Level WARN
}

Write-Log "Verified: $appName is installed ($($found.Name), version $($found.Version))."

# 6. Reboot handling - Datto treats any non-zero exit as a failure, so the job exits 0
#    and the reboot requirement is surfaced in the output (and optionally a UDF) instead.
if ($rebootRequired) {
    Write-Log "REBOOT REQUIRED to finish installing $appName." -Level WARN

    if ($rebootUdf) {
        if ($rebootUdf -match '^\d+$') {
            try {
                $udfValue = "Reboot required: $appName ($(Get-Date -Format 'yyyy-MM-dd'))"
                Set-ItemProperty -Path 'HKLM:\SOFTWARE\CentraStage' -Name "Custom$rebootUdf" -Value $udfValue -ErrorAction Stop
                Write-Log "Reboot flag written to UDF $rebootUdf."
            }
            catch {
                Write-Log "Could not write reboot flag to UDF $rebootUdf : $($_.Exception.Message)" -Level WARN
            }
        }
        else {
            Write-Log "RebootUDF '$rebootUdf' is not a number. Skipping UDF write." -Level WARN
        }
    }
}

Write-Log "Script log: $scriptLog"
Write-Log "===== Local EXE Installer finished ====="
exit 0
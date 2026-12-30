<#
.SYNOPSIS
    Silent install of Logitech Unifying Software (Datto RMM component).

.DESCRIPTION
    Checks whether Logitech Unifying Software is already installed and exits
    cleanly if it is. Otherwise downloads the installer, verifies its
    Authenticode signature, installs it silently, and confirms the install
    through the registry uninstall keys. Safe to re-run.

.NOTES
    Runs as:    SYSTEM (Datto RMM component, PowerShell)
    Exit codes: 0 = installed successfully, or already present
                1 = download, signature, install, or verification failure
    Version:    Unifying 2.52 - final release. Logitech has moved on to
                Logi Options+ / Logi Bolt, so this URL is pinned and may
                eventually be retired.
#>

$DownloadUrl   = "https://download01.logi.com/web/ftp/pub/techsupport/unifying/unifying252.exe"
$InstallerPath = Join-Path $env:TEMP "unifying252.exe"
$SignerPattern = "CN=Logitech"   # Expected signer in the certificate subject

# Returns the Unifying uninstall entry if present (checks 64-bit and 32-bit hives)
function Get-UnifyingInstall {
    Get-ItemProperty -Path @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
    ) -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -like "*Unifying*" } |
        Select-Object -First 1
}

# --- Pre-check: skip if already installed --------------------------------------
$Existing = Get-UnifyingInstall
if ($Existing) {
    Write-Output "Already installed: $($Existing.DisplayName) $($Existing.DisplayVersion). Nothing to do."
    exit 0
}

# --- Download --------------------------------------------------------------------
# Add TLS 1.2 to the allowed protocols (older PowerShell defaults can fail on TLS 1.2-only hosts)
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

# The progress bar slows Invoke-WebRequest considerably in Windows PowerShell 5.1
$ProgressPreference = "SilentlyContinue"

Write-Output "Downloading Logitech Unifying Software..."
try {
    Invoke-WebRequest -Uri $DownloadUrl -OutFile $InstallerPath -UseBasicParsing
}
catch {
    Write-Output "Download failed: $_"
    exit 1
}

# --- Signature check ---------------------------------------------------------------
# Confirm the file is validly signed by Logitech before running it as SYSTEM
$Sig = Get-AuthenticodeSignature $InstallerPath
if ($Sig.Status -ne "Valid" -or $Sig.SignerCertificate.Subject -notmatch $SignerPattern) {
    Write-Output "Signature check failed (status: $($Sig.Status), signer: $($Sig.SignerCertificate.Subject)). Not installing."
    Remove-Item $InstallerPath -Force -ErrorAction SilentlyContinue
    exit 1
}

# --- Install -------------------------------------------------------------------------
Write-Output "Installing Logitech Unifying Software silently..."
try {
    $Proc = Start-Process -FilePath $InstallerPath -ArgumentList "/S" -Wait -PassThru -NoNewWindow
    Write-Output "Installer exit code: $($Proc.ExitCode)"
    if ($Proc.ExitCode -ne 0) { exit 1 }
}
catch {
    Write-Output "Installation failed: $_"
    exit 1
}
finally {
    Remove-Item $InstallerPath -Force -ErrorAction SilentlyContinue
}

# --- Verify --------------------------------------------------------------------------
$Installed = Get-UnifyingInstall
if ($Installed) {
    Write-Output "Installed: $($Installed.DisplayName) $($Installed.DisplayVersion)"
    exit 0
}
else {
    Write-Output "Verification failed: Unifying not found in uninstall keys."
    exit 1
}
# Logitech Unifying Software - silent install (Datto RMM component script)

$DownloadUrl = "https://download01.logi.com/web/ftp/pub/techsupport/unifying/unifying252.exe"
$InstallerPath = Join-Path $env:TEMP "unifying252.exe"


# Older PowerShell defaults can fail on TLS 1.2-only hosts
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

Write-Output "Downloading Logitech Unifying Software..."
try {
    Invoke-WebRequest -Uri $DownloadUrl -OutFile $InstallerPath -UseBasicParsing
}
catch {
    Write-Output "Download failed: $_"
    exit 1
}


# Confirm the file is really signed by Logitech before running it as SYSTEM
$sig = Get-AuthenticodeSignature $InstallerPath
if ($sig.Status -ne "Valid" -or $sig.SignerCertificate.Subject -notmatch "Logitech") {
    Write-Output "Signature check failed (status: $($sig.Status)). Not installing."
    Remove-Item $InstallerPath -Force -ErrorAction SilentlyContinue
    exit 1
}

Write-Output "Installing Logitech Unifying Software silently..."
try {
    $proc = Start-Process -FilePath $InstallerPath -ArgumentList "/S" -Wait -PassThru -NoNewWindow
    Write-Output  "Installer exit code: $($proc.ExitCode)"
    if ($proc.ExitCode -ne 0) { exit 1 }
}
catch {
    Write-Output "Installation failed: $_"
    exit 1
}
finally {
    Remove-Item $InstallerPath -Force -ErrorAction SilentlyContinue
}

$Installed = Get-ItemProperty @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
) -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like "*Unifying*" }

if ($Installed) {
    Write-Output "Installed: $($Installed.DisplayName) $($Installed.DisplayVersion)"
    exit 0
} else {
    Write-Output "Verification failed: Unifying not found in uninstall keys."
    exit 1
}








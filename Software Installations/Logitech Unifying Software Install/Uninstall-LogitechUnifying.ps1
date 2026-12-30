# Logitech Unifying Software - silent uninstall (Datto RMM component)

$UninstallerPath = "C:\Program Files\Common Files\LogiShrd\Unifying\UnifyingUnInstaller.exe"
$UninstallerPathX86 = "${env:ProgramFiles(x86)}\Common Files\LogiShrd\Unifying\UnifyingUnInstaller.exe"

if (Test-Path $UninstallerPath) {
    $Target = $UninstallerPath
} elseif (Test-Path $UninstallerPathX86) {
    $Target = $UninstallerPathX86
} else {
    Write-Output "Uninstaller not found in either Program Files location."
    exit 1
}


Write-Output "Uninstalling Logitech Unifying Software Silently..."
try {
    $proc = Start-Process -FilePath $Target -ArgumentList "/S" -Wait -PassThru -NoNewWindow
    Write-Output "Uninstaller exit code: $($proc.ExitCode)"
    if ($proc.ExitCode -ne 0) { exit 1 }
}
catch {
    Write-Output "Uninstallation failed: $_"
    exit 1
}


$StillInstalled = Get-ItemProperty @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
) -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like "*Unifying*" }


if ($StillInstalled) {
    Write-Output "Verification failed: Unifying still present in uninstall keys."
    exit 1
} else {
    Write-Output "Unifying successfully removed."
    exit 0
}
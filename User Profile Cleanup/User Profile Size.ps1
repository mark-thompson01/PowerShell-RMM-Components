$user = $env:usrUsername
if ([string]::IsNullOrWhiteSpace($user)) {
    Write-Output "No username provided"
    exit 1
}

$path = "C:\Users\$user"

if (-not (Test-Path $path)) {
    Write-Output "Profile path not found: $path"
    exit 1
}

$bytes = (Get-ChildItem $path -Recurse -Force -File -ErrorAction SilentlyContinue |
          Measure-Object Length -Sum).Sum
$sizeGB = [Math]::Round($bytes / 1GB, 1)

Write-Output "Profile: $user"
Write-Output "Path: $path"
Write-Output "Size: $sizeGB GB"

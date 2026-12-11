$user = $env:usrUsername
$path = "C:\Users\$user"

if (-not (Test-Path $path)) {
   Write-Output "Profile path not found: $path"
   exit 1
}

$bytes = (Get-ChildItem $path -Recurse -Force -File -ErrorAction SilentlyContinue |
          Measure-Object Length -Sum).-Sum

Write-Output ("{0}: {1:N1} GB" -f $path, ($bytes / 1GB))

Write-Output "Profile: $user"
Write-Output "Path: $path"
Write-Output "Size: $sizeGB GB"
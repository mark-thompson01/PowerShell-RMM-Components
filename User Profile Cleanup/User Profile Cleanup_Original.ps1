$user = $env:usrUsername

$p = Get-CimInstance Win32_UserProfile |
     Where-Object { $_.LocalPath -eq "C:\Users\$user" }

if (-not $p) {
    Write-Output "No profile found for $user"
    exit 1
}

if ($p.Special) {
    Write-Output "Refusing to remove a special profile"
    exit 1
}

if ($p.Loaded) {
    Write-Output "$user profile is loaded - log them off first"
    exit 1
}

$size = (
    Get-ChildItem $p.LocalPath -Recurse -Force -ErrorAction SilentlyContinue |
    Measure-Object Length -Sum
).Sum / 1GB

Write-Output ("Removing {0} ({1:N1} GB)" -f $p.LocalPath, $size)

$p | Remove-CimInstance

$cDrive = Get-PSDrive -Name C | Select-Object -First 1
$freeSpaceGB = [Math]::Round(($cDrive.Free / 1GB), 1)

Write-Output "Done. Free on C: $freeSpaceGB GB"
# Detailed Checks, Research, and Script Modifications

#### Original Script generated with the use of Microsoft Copilot.
#### Reviewing it in detail here

## 1. Get the username

#### Finding:
The script reads the target username from <code>$env:usrUsername</code>. That isn't a built-in Windows environment variable; it only exists when the RMM passes it in as a component variable. If it isn't set, or holds only spaces, the script has no username to work with. 

#### Verification: 
PowerShell returns $null for an environment variable that isn't set, without raising an error. The script then builds the path [C:\Users], which matches no profile. It exist 1 with "No profile found for" and a blank name. It fails safely and deletes nothing, but the message points to a missing profile when the real cause is a missing username.

#### Before:

```powershell
$user = $env:usrUsername
$p = Get-CimInstance Win32_UserProfile |
     Where-Object { $_.LocalPath -eq "C:\Users\$user" }
```

#### After:

```powershell
$user = $env:usrUsername
if ([string]::IsNullOrWhiteSpace($user)) {
    Write-Output "No username provided"
    exit 1
}

$p = Get-CimInstance Win32_UserProfile |
     Where-Object { $_.LocalPath -eq "C:\Users\$user" }
```



#### Resolution: 
Added a check right after the variable is read, before the profile lookup. <code>[string]::IsNullOrWhiteSpace()</code> catches a null, empty, or spaces-only value, which covers a variable typed as a single space by accident. A plain <code>if (-not $user)</code> would miss that case. 

#### Outcome: 
A missing username now produces a clear "No username provided" messages and exits 1, so the RMM reports the job as failed with no real cause. The behavior with a valid username is changed. 

<br>
<br>

## 2. Locate the profile

Finding:
A WMI query failure is reported as a missing profile

#### Source: 
Microsoft Copilot review (possible access-denied on the CIM/WMI query), followed up with Claude. 

#### Finding:
The script finds the profile with <code>Get-CimInstance Win32_UserProfile</code>. If that query fails 
(WMI is stopped, disabled, or broken), the error is non-terminating: PowerShell prints it and keeps going.
<code>$p</code> ends up empty, and the script reports "No profile found for <user>", which points at the profile when the real cause is WMI.

#### Verification:
- Copilots access-denied concern doesn't apply when the script runs as SYSTEM through an RMM, and reading profile information doesn't usually need elevation anyway. 

- WMI (the <code>Winmgmt</code> service) is a core Windows services that starts automatically on Windows 10 and 11. It doesn't need to be enabled, and a local query doesn't need WinRM.

- The script doesn't start or repair WMI. A failed query is a real possibility on a broken machine, even if it's rare. 

#### Before:

```powershell
$p = Get-CimInstance Win32_UserProfile |
     Where-Object { $_.LocalPath -eq "C:\Users\$user" }
```

#### After:

```powershell
try {
    $p = Get-CimInstance Win32_UserProfile -ErrorAction Stop |
         Where-Object { $_.LocalPath -eq "C:\Users\$user" }
}
catch {
    Write-Output "Could not query user profiles (WMI): $($_.Exception.Message)"
    exit 1
}
```


#### Resolution:
Wrapped the query in <code>try/catch</code> and added <code>-ErrorAction Stop</code>, which turns a WMI failure into a terminating error that <code>catch</code> can handle. The script now stops before any other check or deletion and reports Windows' own error message. It deliberately doesn't try to repair or enable WMI: a disabled or broken WMI service needs a person to look at it, and fixing it is outside this scripts purpose.

#### Outcome:
A WMI failure now gives a clear message and exit 1, so Datto shows the real cause. When WMI works, nothing changes, and "No profile found" only appears when the profile really doesn't exist. 


<br>
<br>

## 3. Check if profile is special


### Finding:
The special profile check doesn't protect important profiles in C:\Users

#### Source:
Microsoft Copilot review, followed up with Claude

#### Finding: 
The script refuses to remove a profile marked <code>Special</code>. Windows only sets that flag for the built-in service accounts (SYSTEM, LocalService, NetworkService), whose profiles aren't in <code>C:\Users</code>. Every profile in <code>C:\Users</code> reports <code>Special = $false</code>, including the built-in Administrator, a local admin account, and leftovers like <code>defaultuser0</code>. If one of those names was entered in the the RMM variable and profile wasn't loaded, the script would remove it. 

#### Verification:
- <code>Special</code> only covers the system service profiles, which are stored under <code>C:\Windows</code>. The script's <code>C:\Users\$user</code> match would never find them, so the existing check almost never fires.

- Removing a profile doesn't delete the account. It deletes the profile folder and its registry entry, and Windows creates a fresh profile at next sign-in. The impact is lost files and settings for that account, not a broken machine. 

- The <code>Loaded</code> check protects a profile while a service is running under that account, but not while the service is stopped. 

#### Before:

```powershell
if ($p.Special) {
    Write-Output "Refusing to remove a special profile"
    exit 1
}
```

#### After:

```powershell
if ($p.Special) {
    Write-Output "Refusing to remove a special profile"
    exit 1
}

$protected = @('Administrator', 'defaultuser0')
if ($protected -contains $user -or $p.SID -like '*-500') {
    Write-Output "Refusing to remove protected profile: $user"
    exit 1
}
```

#### Resolution: 
Kept the <code>Special</code> check as a backup and added a protected-accounts check right after it:
-<code>$protected</code> lists account names the script should never remove. <code>-contains</code> ignores case, so <code>administrator</code> matches too. Add the local admin account name if the environment uses one. 

- <code>$p.SID -like '*-500'</code> catches the built-in Administrator even if it's been renamed, because that accounts SID always ends in <code>-500</code>.

#### Outcome:
The script now refuses to remove the built-in Administrator (renamed or not) and any account on the protected list, exiting 1 with a clear message. Profiles of regular users behave as before.

<br>
<br>

# 4. Check whether the profile is loaded

### Finding: 
A loaded profile is blocked without saying why. 

#### Source: 
Microsoft Copilot review, followed up with Claude. 

#### Finding: 
The script correctly refuses to remove a loaded profile, but it only says "log them off first." A profile can stay loaded when nobody appears to be signed in: a disconnected RDP session, a service running as that account, or another process holding the profile's registry hive open. The output doesn't show which of these it is, so whoever runs the script has to go find out.

#### Verification:
- These aren't false positives. In each case the profile is really is in use, and removing it would fail or leave it half-deleted. The <code>Loaded</code> check is the right stop. 

- <code>quser</code> lists every session on the machine, including disconnected ones (<code>Disc</code>), and works when the script runs as SYSTEM. 

- <code>Win32_Service</code> shows the account each services runs as (<code>StartName</code>), in the formats <code>DOMAIN\user</code>, <code>.\user</code>, or <code>user@domain</code>.

- Scheduled tasks and other processes holding the hive aren't easy to detect from the script. A reboot clears them. 

#### Before: 

````powershell
if ($p.Loaded) {
    Write-Output "$user profile is loaded - log them off first"
    exit 1
}
````


#### After:

```powershell
if ($p.Loaded) {
    Write-Output "$user profile is loaded - log them off first"

    # Sessions for this user, including disconnected RDP sessions
    $sessions = quser 2>$null |
        Select-String -Pattern "\b$([regex]::Escape($user))\b"
    if ($sessions) {
        Write-Output "Sessions for ${user}:"
        $sessions | ForEach-Object { Write-Output "  $($_.Line.Trim())" }
    }

    # Services configured to run as this account
    $services = Get-CimInstance Win32_Service -ErrorAction SilentlyContinue |
        Where-Object { $_.StartName -like "*\$user" -or $_.StartName -like "$user@*" }
    if ($services) {
        Write-Output "Services running as ${user}:"
        $services | ForEach-Object { Write-Output "  $($_.Name) ($($_.State))" }
    }

    if (-not $sessions -and -not $services) {
        Write-Output "No session or service found - another process may be holding the profile. A reboot usually clears it."
    }
    exit 1
}
```
#### Resolution: 
Kept the block-and-exit behavior and added reporting before the exit:

- <code>quser</code>, filtered to whole-word matches on the username, lists the user's sessions, including disconnected ones. <code>[regex]::Escape</code> handles usernames and characters like <code>.</code>, and <code>2>$null</code> hides the error <code>quser</code> prints when nobody is signed in.

- <code>Win32_Service</code> lists any service configured to run as the account, with their state. 

- If neither turns anything up, the script says another process may be holding the profile and suggests a reboot.

- <code>${user}:</code> uses braces because PowerShell would read <code>$user:</code> as a scope name and print blank. 

Signing off disconnected sessions automatically (<code>logoff <ID></code> was deliberately left out: it would close the user's open work and lose anything unsaved. The script reports the session, and a person decides.

#### Outcome: 
A loaded profile is still never removed, and the script still exits 1. The RMM output now shows what's holding the profile (a session, a service, or neither), so the next step is clear without investigating the machine.

<br>
<br>

# 5. Remove the profile
### 
Finding: Profile removal isn't verified

**Source:** Microsoft Copilot review, followed up with Claude.

**Finding**
The script removes the profile with `$p | Remove-CimInstance` but never checks the result. There's no error handling, so a failed or partial removal still prints "Done" and exits 0, and Datto reports success. Profile removal isn't always clean: the registry entry can be removed while files remain, or files in use can block the folder from being fully deleted.

**Verification**
- `Remove-CimInstance` has no `-ErrorAction Stop` and no `try`/`catch`, so a removal error doesn't stop the script or change its exit code.
- A profile has two parts: its registration (stored in the registry and exposed through `Win32_UserProfile`) and its folder under `C:\Users`. Either one can be left behind.
- A separate check for locked files beforehand isn't practical: it's slow on large profiles, and a file can still get locked between the check and the removal. The existing `Loaded` check already blocks the most common cause, a signed-in user or a running service.

**Before**

```powershell
$p | Remove-CimInstance
```

**After**

```powershell
$sid  = $p.SID
$path = $p.LocalPath

try {
    $p | Remove-CimInstance -ErrorAction Stop
}
catch {
    Write-Output "Removal failed: $($_.Exception.Message)"
}

# Confirm both halves are gone
$regLeft  = Get-CimInstance Win32_UserProfile -Filter "SID='$sid'" -ErrorAction SilentlyContinue
$fileLeft = Test-Path -LiteralPath $path

if ($regLeft -or $fileLeft) {
    if ($regLeft)  { Write-Output "Profile is still registered for $user" }
    if ($fileLeft) { Write-Output "Profile folder still exists: $path - files may be in use. Reboot and check again." }
    exit 1
}
```

**Resolution**
- Saved the profile's SID and folder path before removal so they can be checked afterward.
- Wrapped the removal in `try`/`catch` with `-ErrorAction Stop` to record Windows' error message. The `catch` deliberately doesn't exit, so the script still checks and reports what was left behind.
- After removal, checks that the profile is no longer registered (query by SID) and that the folder is gone (`Test-Path -LiteralPath`). If either remains, the script reports which one and exits 1.
- Locked files are covered by the folder check, not a separate step: anything that was in use leaves the folder behind, and the message suggests a reboot.
- The script deliberately doesn't delete leftover files itself. Profile folders contain junctions, and `Remove-Item -Recurse` in Windows PowerShell 5.1 can follow a junction and delete files outside the profile.

**Outcome**
The script only reports "Done" and exits 0 when the profile is fully removed. A failed or partial removal exits 1 and says exactly what remains. If only the folder is left, re-running the script will report "No profile found", because the registration is already gone; the leftover folder needs manual cleanup after a reboot.

**Testing (VM)**
1. **Clean removal:** run against a signed-out test user → expect no leftover messages, "Done. Free on C:", exit 0. Confirm the folder is gone from `C:\Users`.
2. **Locked file:** create a new test user, sign in and out once, then from an admin PowerShell window hold a file open in their profile:
   ```powershell
   $fs = [System.IO.File]::Open("C:\Users\<testuser>\Documents\lock.txt", 'OpenOrCreate', 'ReadWrite', 'None')
   ```
   Run the script → expect "Profile folder still exists", exit 1. "Removal failed" and "Profile is still registered" may also appear, depending on how far Windows got.
3. **Clean up after the locked test:** run `$fs.Close()`, then re-run the script → if the registration was already removed, expect "No profile found". Delete the leftover folder manually.















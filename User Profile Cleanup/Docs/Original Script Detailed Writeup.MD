# Detailed Checks, Research, and Script Modifications

#### Original Script generated with the use of Microsoft Copilot.
#### Reviewing it in detail here

## 1. Get the username

#### Finding:
The script reads the target username from <code>$env:usrUsername</code>. That isn't a built-in Windows environment variable; it only exists when the RMM passes it in as a component variable. If it isn't set, or holds only spaces, the script has no username to work with. 

#### Verification: 
PowerShell returns $null for an environment variable that isn't set, without raising an error. The script then builds the path [C:\Users], which matches no profile. It exist 1 with "No profile found for" and a blank name. It fails safely and deletes nothing, but the message points to a missing profile when the real cause is a missing username.

#### Before:
<code>$user = $env:usrUsername</code><br>
<code>$p = Get-CimInstance Win32_UserProfile |</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Where-Object { $_.LocalPath -eq "C:\Users\$user" }</code>

#### After:
<code>$user = $env:usrUsername</code><br>
<code>if ([string]::IsNullOrWhiteSpace($user)) {</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Write-Output "No username provided"</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>exit 1</code><br>
<code>}</code>

<code>$p = Get-CimInstance Win32_UserProfile |</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Where-Object { $_.LocalPath -eq "C:\Users\$user" }</code>


#### Resolution: 
Added a check right after the variable is read, before the profile lookup. <code>[string]::IsNullOrWhiteSpace()</code> catches a null, empty, or spaces-only value, which covers a variable typed as a single space by accident. A plain <code>if (-not $user)</code> would miss that case. 

#### Outcome: 
A missing username now produces a clear "No username provided" messages and exits 1, so the RMM reports the job as failed with no real cause. The behavior with a valid username is changed. 

<br>
<br>

## 2. Locate the profile

<code>$p = Get-CimInstance Win32_UserProfile |</code><br>
<code>Where-Object { $_.LocalPath -eq "C:\Users\$user" }</code><br>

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

#### Before
<code>$p = Get-CimInstance Win32_UserProfile |</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Where-Object { $_.LocalPath -eq "C:\Users\$user" }</code>

#### After
<code>try {</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>$p = Get-CimInstance Win32_UserProfile -ErrorAction Stop |</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Where-Object { $_.LocalPath -eq "C:\Users\$user" }</code><br>
<code>}</code><br>
<code>catch {</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Write-Output "Could not query user profiles (WMI): $($_.Exception.Message)"</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>exit 1</code><br>
<code>}</code>

#### Resolution:
Wrapped the query in <code>try/catch</code> and added <code>-ErrorAction Stop</code>, which turns a WMI failure into a terminating error that <code>catch</code> can handle. The script now stops before any other check or deletion and reports Windows' own error message. It deliberately doesn't try to repair or enable WMI: a disabled or broken WMI service needs a person to look at it, and fixing it is outside this scripts purpose.

#### Outcome:
A WMI failure now gives a clear message and exit 1, so Datto shows the real cause. When WMI works, nothing changes, and "No profile found" only appears when the profile really doesn't exist. 


<br>
<br>

## 3. Check if profile is special

<code>if ($p.Special) {</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Write-Output "Refusing to remove a special profile"</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>exit 1</code><br>
<code>}</code>

The special profile check doesn't protect important profiles in C:\Users
#### Source
Microsoft Copilot review, followed up with Claude

#### Finding: 
The script refuses to remove a profile marked <code>Special</code>. Windows only sets that flag for the built-in service accounts (SYSTEM, LocalService, NetworkService), whose profiles aren't in <code>C:\Users</code>. Every profile in <code>C:\Users</code> reports <code>Special = $false</code>, including the built-in Administrator, a local admin account, and leftovers like <code>defaultuser0</code>. If one of those names was entered in the the RMM variable and profile wasn't loaded, the script would remove it. 

#### Verification:
- <code>Special</code> only covers the system service profiles, which are stored under <code>C:\Windows</code>. The script's <code>C:\Users\$user</code> match would never find them, so the existing check almost never fires.

- Removing a profile doesn't delete the account. It deletes the profile folder and its registry entry, and Windows creates a fresh profile at next sign-in. The impact is lost files and settings for that account, not a broken machine. 

- The <code>Loaded</code> check protects a profile while a service is running under that account, but not while the service is stopped. 

#### Before:
<code>if ($p.Special) {</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Write-Output "Refusing to remove a special profile"</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>exit 1</code><br>
<code>}</code>

#### After: 
<code>if ($p.Special) {</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Write-Output "Refusing to remove a special profile"</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>exit 1</code><br>
<code>}</code>

<code>$protected = @('Administrator', 'defaultuser0')</code><br>
<code>if ($protected -contains $user -or $p.SID -like '*-500') {</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Write-Output "Refusing to remove protected profile: $user"</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>exit 1</code>
<code>}</code>

#### Resolution: 
Kept the <code>Special</code> check as a backup and added a protected-accounts check right after it:
-<code>$protected</code> lists account names the script should never remove. <code>-contains</code> ignores case, so <code>administrator</code> matches too. Add the local admin account name if the environment uses one. 

- <code>$p.SID -like '*-500'</code> catches the built-in Administrator even if it's been renamed, because that accounts SID always ends in <code>-500</code>.

#### Outcome:
The script now refuses to remove the built-in Administrator (renamed or not) and any account on the protected list, exiting 1 with a clear message. Profiles of regular users behave as before.

<br>
<br>

# 4. Check whether the profile is loaded

#### Finding: 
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
<code>if ($p.Loaded) {</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Write-Output "$user profile is loaded - log them off first"</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>exit 1</code><br>
<code>}</code>

#### After: 
<code>if ($p.Loaded) {</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Write-Output "$user profile is loaded - log them off first"</code><br>

&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;# Sessions for this user, including disconnected RDP sessions
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>$sessions = quser 2>$null |</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Select-String -Pattern "\b$([regex]::Escape($user))\b"</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>if ($sessions) {</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Write-Output "Sessions for ${user}:"</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>$sessions | ForEach-Object { Write-Output " $($_.Line.Trim())" }</code><br>
<code>}</code>
<br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;# Services configured to run as this account
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>$services = Get-CimInstance Win32_Service -ErrorAction SilentlyContinue |</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Where-Object { $_.StartName -lie "*\$user" -or $_.StartName -like "$user@*" }</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>if ($services) { {</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Write-Output "Services running as ${user}:"</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>$services | ForEach-Object { Write-Output " $($_.Name) ($($_.State))" }</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>}</code><br>

&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>if (-not $sessions -and -not $services) {</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>Write-Output "No session or service found - another process may be holding the profile. A reboot usually clears it."</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>}</code><br>
&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<code>exit 1</code><br>
<code>}</code><br>
















# User Profile Cleanup - Detailed Review of Original Generated Script

#### Original Script generated with the use of Microsoft Copilot.
#### Reviewing it in detail here

## Get the username
The script uses <code>$env:usrUsername</code>
Which is custom. If nothing sets beforehand, the script will likely fail to find the profile.

#### Finding: The script reads the target username from <code>$env:usrUsername</code>. That isn't a built-in Windows environment variable; it only exists when the RMM passes it in as a component variable. If it isn't set, or holds only spaces, the script has no username to work with. 

#### Verification: PowerShell returns $null for an environment variable that isn't set, without raising an error. The script then builds the path [C:\Users], which matches no profile. It exist 1 with "No profile found for" and a blank name. It fails safely and deletes nothing, but the message points to a missing profile when the real cause is a missing username.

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




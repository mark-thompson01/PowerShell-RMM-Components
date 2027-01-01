<#
.SYNOPSIS
    Removes a Microsoft Entra device join during endpoint provisioning, then proves it worked.

.DESCRIPTION
    Datto RMM component. Runs as SYSTEM, after the local account is set up and BEFORE the
    component that joins the endpoint to the Windows domain.

    1. Reads the join state and decides whether anything needs to be done.
    2. Runs dsregcmd /leave only if the device is Entra joined.
    3. Polls until the device reports it has left, instead of sleeping for a fixed time.
    4. Reports (does not delete) per-user work account registrations and MDM enrollments.

    It does not delete registry keys, user profiles, or the device object in Entra ID.

.NOTES
    Target:   Windows PowerShell 5.1
    Datto variable (optional): DryRun = true   Reports what would happen, changes nothing.

    Exit 0 = Device is not Entra joined and nothing was left behind
    Exit 1 = Failed or refused to run
    Exit 2 = Not Entra joined, but leftovers were found that need a manual look
#>

$ErrorActionPreference = 'Stop'
$TimeoutSeconds = 90
$PollSeconds    = 5
$DryRun         = $env:DryRun -eq 'true'

# A 32-bit process cannot see dsregcmd.exe in System32, so go through Sysnative.
$systemFolder = 'System32'
if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
    $systemFolder = 'Sysnative'
}
$DsRegCmd = "$env:SystemRoot\$systemFolder\dsregcmd.exe"

function Write-Status {
    param([string]$Message, [string]$Level = 'INFO')
    Write-Output ('{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message)
}

function Get-JoinState {
    # Turns the "Name : Value" lines from dsregcmd /status into something we can test.
    $state = @{}
    foreach ($line in (& $DsRegCmd /status)) {
        if ($line -match '^\s*(AzureAdJoined|DomainJoined|TenantName|TenantId|DeviceId)\s*:\s*(.+?)\s*$') {
            $state[$Matches[1]] = $Matches[2]
        }
    }
    if ($state['AzureAdJoined'] -notin 'YES', 'NO' -or $state['DomainJoined'] -notin 'YES', 'NO') {
        throw 'Could not read AzureAdJoined / DomainJoined from dsregcmd /status.'
    }
    $state
}

function Get-WorkAccount {
    # "Registered" accounts are stored per user. SYSTEM cannot see them in dsregcmd /status,
    # so check each loaded user hive. Signed-out users are not loaded and are not checked.
    $users = [Microsoft.Win32.RegistryKey]::OpenBaseKey('Users', 'Registry64')
    foreach ($sid in $users.GetSubKeyNames()) {
        if ($sid -notmatch '^S-1-(5-21|12-1)-[\d-]+$') { continue }
        $joinInfo = $users.OpenSubKey("$sid\Software\Microsoft\Windows NT\CurrentVersion\WorkplaceJoin\JoinInfo")
        if (-not $joinInfo) { continue }
        foreach ($name in $joinInfo.GetSubKeyNames()) {
            'User {0}: {1}' -f $sid, $joinInfo.OpenSubKey($name).GetValue('UserEmail')
        }
    }
}

function Get-MdmEnrollment {
    # Only GUID keys with a UPN are reported. Windows has its own keys in here too.
    $hklm = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', 'Registry64')
    $root = $hklm.OpenSubKey('SOFTWARE\Microsoft\Enrollments')
    if (-not $root) { return }
    foreach ($name in $root.GetSubKeyNames()) {
        if ($name -notmatch '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$') { continue }
        $key = $root.OpenSubKey($name)
        if ($key.GetValue('UPN')) {
            '{0}: Provider={1}, UPN={2}' -f $name, $key.GetValue('ProviderID'), $key.GetValue('UPN')
        }
    }
}

try {
    Write-Status '===== Entra device join removal starting ====='

    # --- Step 1: Check before acting ---
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $isAdmin  = ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not ($identity.IsSystem -or $isAdmin)) { throw 'Must run as SYSTEM or an elevated administrator.' }

    $before = Get-JoinState
    Write-Status ('Before: AzureAdJoined={0}, DomainJoined={1}' -f $before['AzureAdJoined'], $before['DomainJoined'])

    if ($before['DomainJoined'] -eq 'YES') {
        throw 'Device is already domain joined. This component is for provisioning only. Nothing was changed.'
    }

    # --- Step 2: Leave, only if joined ---
    if ($before['AzureAdJoined'] -eq 'NO') {
        Write-Status 'Device is not Entra joined. Skipping dsregcmd /leave.'
    }
    elseif ($DryRun) {
        Write-Status ('DRY RUN: would leave tenant {0}, DeviceId {1}.' -f $before['TenantName'], $before['DeviceId'])
    }
    else {
        # Keep the DeviceId in the log. It identifies the object to clean up in Entra ID.
        Write-Status ('Leaving tenant {0} ({1}), DeviceId {2}' -f $before['TenantName'], $before['TenantId'], $before['DeviceId'])
        & $DsRegCmd /leave
        Write-Status "dsregcmd /leave exit code: $LASTEXITCODE"

        # --- Step 3: Wait for proof, not for a timer ---
        $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
        do {
            Start-Sleep -Seconds $PollSeconds
            $after = Get-JoinState
        } while ($after['AzureAdJoined'] -eq 'YES' -and (Get-Date) -lt $deadline)

        if ($after['AzureAdJoined'] -eq 'YES') {
            throw "Device is still Entra joined after $TimeoutSeconds seconds."
        }
        Write-Status 'Confirmed: AzureAdJoined=NO'
    }

    # --- Step 4: Report leftovers, delete nothing ---
    $leftovers = @(Get-WorkAccount | ForEach-Object { "Work account registration - $_" })
    $leftovers += @(Get-MdmEnrollment | ForEach-Object { "MDM enrollment - $_" })
    foreach ($item in $leftovers) { Write-Status $item 'WARN' }

    if ($DryRun) {
        Write-Status '===== Dry run finished. Nothing was changed. ====='
        exit 0
    }
    if ($leftovers.Count -gt 0) {
        Write-Status "===== Not Entra joined, but $($leftovers.Count) leftover(s) need review =====" 'WARN'
        exit 2
    }
    Write-Status '===== Success: not Entra joined, no leftovers found ====='
    exit 0
}
catch {
    Write-Status "$($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))" 'ERROR'
    Write-Status '===== Failed =====' 'ERROR'
    exit 1
}

#Requires -Version 5
<#
  Tenant 0 - freeze watchdog for the Windows VMs (Windows host).

  Why: with Hyper-V active (WSL2, Docker Desktop, VBS...) VirtualBox runs its guests on
  Hyper-V (the "NEM" backend). In that mode a Windows guest can hang from the inside:
  the OS stops (its clock stops, the screen never changes, WinRM goes silent) while
  VirtualBox keeps reporting the VM as "running". Ansible then waits on a host that will
  never answer (UNREACHABLE, "No route to host"). The VM does not crash, so VirtualBox
  never restarts it. This script does.

  How: every INTERVAL seconds, for every running Windows VM of this lab (Prefix-*):
    1. ask WinRM through the VM's NAT port forward (any HTTP reply means "alive");
    2. only when WinRM is silent, take a screenshot and hash it (a console that Windows
       has blanked is woken with a Shift key first).
  A VM is "frozen" when WinRM has been silent AND the screen has been pixel-identical for
  FrozenMinutes in a row. A normal reboot, a domain promotion or "Working on updates"
  keeps changing the screen (spinner, percentages), so it is never mistaken for a hang.
  A frozen VM gets `VBoxManage controlvm <vm> reset` (a hard reset: Windows boots again,
  the lab's startup task re-asserts the lab IP, Ansible's wait_for_connection carries on).
  At most MaxResets per VM and a cooldown between resets, so a VM that never recovers is
  reported instead of being reset forever.

  Started and stopped automatically by `lab up` / `lab provision` (lab.ps1); run it by
  hand with `.\lab.ps1 watch`. Turn it off with PTL_WATCHDOG=0. It only reads state and
  resets frozen VMs: it never creates, deletes or changes a VM.

  -Once     print one diagnosis table (state, WinRM, screen stability) and exit
  -DryRun   detect and log, but never reset
  -NoRun    only define the functions (used by the tests)
#>
param(
    [string]$Prefix = 'PTL',
    [int]$ParentPid = 0,
    [string]$StopFile = '',
    [string]$LogFile = '',
    [int]$IntervalSec = 60,
    [int]$FrozenMinutes = 10,
    [int]$MaxResets = 3,
    [int]$CooldownMinutes = 15,
    [switch]$Once,
    [switch]$DryRun,
    [switch]$NoRun
)

$script:VBoxManage = 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe'
if (-not (Test-Path $script:VBoxManage)) {
    $cmd = Get-Command VBoxManage -ErrorAction SilentlyContinue
    if ($cmd) { $script:VBoxManage = $cmd.Source }
}

function Write-Log {
    param([string]$Text)
    $line = '[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $Text
    Write-Host $line
    if ($LogFile) { try { Add-Content -Path $LogFile -Value $line -ErrorAction Stop } catch { } }
}

# --- pure helpers (covered by tests) ---------------------------------------------------

# `VBoxManage list vms` -> names of this lab's VMs ("PTL2-DC01" {uuid}); "PTL-" never
# matches "PTL2-" because the dash must follow the prefix directly.
function Get-LabVmNames {
    param([string[]]$Lines, [string]$Prefix)
    foreach ($l in $Lines) {
        if ($l -match '^"(?<n>[^"]+)"\s+\{') {
            $n = $Matches['n']
            if ($n.StartsWith("$Prefix-", [StringComparison]::OrdinalIgnoreCase)) { $n }
        }
    }
}

# `VBoxManage showvminfo --machinereadable` -> hashtable key -> value (quotes removed)
function ConvertFrom-MachineReadable {
    param([string[]]$Lines)
    $h = @{}
    foreach ($l in $Lines) {
        $i = $l.IndexOf('=')
        if ($i -gt 0) { $h[$l.Substring(0, $i).Trim('"')] = $l.Substring($i + 1).Trim('"') }
    }
    $h
}

# The host port of the NAT forward that reaches WinRM (guest 5985); 0 when there is none.
# Forwarding(n)="name,tcp,127.0.0.1,55985,,5985"
function Get-WinRmHostPort {
    param([hashtable]$Info)
    foreach ($k in $Info.Keys) {
        if ($k -like 'Forwarding(*)') {
            $f = $Info[$k] -split ','
            if ($f.Count -ge 6 -and $f[1] -eq 'tcp' -and $f[5] -eq '5985') { return [int]$f[3] }
        }
    }
    0
}

# One observation of one VM. State = @{ LastHash; SameSince }. Returns $true when the VM
# has been silent (no WinRM) with an unchanged screen for FrozenMinutes in a row.
function Update-FreezeState {
    param([hashtable]$State, [bool]$Alive, [string]$Hash, [datetime]$Now, [int]$FrozenMinutes)
    $same = (-not $Alive) -and $Hash -and ($Hash -eq $State.LastHash)
    $State.LastHash = $Hash
    if (-not $same) { $State.SameSince = $null; return $false }
    if ($null -eq $State.SameSince) { $State.SameSince = $Now }
    return (($Now - $State.SameSince).TotalMinutes -ge $FrozenMinutes)
}

# --- probes ----------------------------------------------------------------------------

function Get-VmInfo {
    param([string]$Vm)
    $lines = & $script:VBoxManage showvminfo $Vm --machinereadable 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $lines) { return $null }
    ConvertFrom-MachineReadable $lines
}

# Any HTTP answer from WinRM (even 401/405) means the guest is alive.
function Test-WinRmAlive {
    param([int]$Port, [int]$TimeoutMs = 8000)
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $c.BeginConnect('127.0.0.1', $Port, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne($TimeoutMs)) { return $false }
        $c.EndConnect($iar)
        $s = $c.GetStream()
        $s.ReadTimeout = $TimeoutMs
        $s.WriteTimeout = $TimeoutMs
        $req = [Text.Encoding]::ASCII.GetBytes("GET /wsman HTTP/1.1`r`nHost: 127.0.0.1`r`nConnection: close`r`n`r`n")
        $s.Write($req, 0, $req.Length)
        $buf = New-Object byte[] 16
        $n = $s.Read($buf, 0, $buf.Length)
        return ($n -ge 5 -and [Text.Encoding]::ASCII.GetString($buf, 0, 5) -eq 'HTTP/')
    }
    catch { return $false }
    finally { $c.Close() }
}

# SHA-256 of one screenshot of the VM console; $null when it cannot be taken.
function Get-ScreenHashOnce {
    param([string]$Vm)
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('ptl-wd-{0}.png' -f [guid]::NewGuid().ToString('N'))
    try {
        & $script:VBoxManage controlvm $Vm screenshotpng $tmp 2>&1 | Out-Null
        if ((Test-Path $tmp) -and (Get-Item $tmp).Length -gt 0) {
            return (Get-FileHash -Algorithm SHA256 -Path $tmp).Hash
        }
        return $null
    }
    catch { return $null }
    finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
}

# What the screen looks like, as a string that changes when the screen changes.
# Windows turns the display off after a while (the console then reports "blank" and
# VBoxManage cannot capture it). A live guest brings it back on a key press and a frozen
# one cannot, so a harmless Shift is sent first; if it is still blank the answer is the
# constant 'BLANK' (a guest that stays blank, silent and unresponsive is as good as frozen).
function Get-ScreenHash {
    param([string]$Vm)
    $h = Get-ScreenHashOnce $Vm
    if ($h) { return $h }
    & $script:VBoxManage controlvm $Vm keyboardputscancode 2a aa 2>&1 | Out-Null
    Start-Sleep -Seconds 3
    $h = Get-ScreenHashOnce $Vm
    if ($h) { return $h }
    return 'BLANK'
}

function Get-WindowsVms {
    $names = @(Get-LabVmNames -Lines @(& $script:VBoxManage list vms 2>$null) -Prefix $Prefix)
    foreach ($n in $names) {
        $info = Get-VmInfo $n
        if ($info -and $info['ostype'] -like 'Windows*') {
            [pscustomobject]@{ Name = $n; State = $info['VMState']; Port = (Get-WinRmHostPort $info) }
        }
    }
}

function Test-ShouldStop {
    if ($StopFile -and (Test-Path $StopFile)) { return $true }
    if ($ParentPid -gt 0 -and -not (Get-Process -Id $ParentPid -ErrorAction SilentlyContinue)) { return $true }
    $false
}

# --- modes -----------------------------------------------------------------------------

function Invoke-Diagnosis {
    $vms = @(Get-WindowsVms)
    if (-not $vms) { Write-Log "No Windows VM named $Prefix-* found."; return }
    foreach ($v in $vms) {
        $alive = if ($v.Port -gt 0 -and $v.State -eq 'running') { Test-WinRmAlive $v.Port } else { $null }
        $h1 = if ($v.State -eq 'running') { Get-ScreenHash $v.Name } else { $null }
        Start-Sleep -Seconds 5
        $h2 = if ($v.State -eq 'running') { Get-ScreenHash $v.Name } else { $null }
        $short = if ($h1) { $h1.Substring(0, 8) } else { '-' }
        $stable = if ($h1 -and $h2) { if ($h1 -eq $h2) { 'identical' } else { 'changing' } } else { '-' }
        Write-Log ('{0,-14} state={1,-9} winrm={2,-7} port={3,-6} screen={4} ({5} after 5 s)' -f $v.Name, $v.State, $alive, $v.Port, $short, $stable)
    }
}

function Invoke-Watch {
    Write-Log "Freeze watchdog on for $Prefix-* Windows VMs (every $IntervalSec s; frozen = no WinRM and a still screen for $FrozenMinutes min$(if ($DryRun) { '; DRY RUN' }))."
    $states = @{}
    $resets = @{}
    $lastReset = @{}
    while (-not (Test-ShouldStop)) {
        foreach ($v in @(Get-WindowsVms)) {
            if (-not $states.ContainsKey($v.Name)) {
                $states[$v.Name] = @{ LastHash = $null; SameSince = $null }
                $resets[$v.Name] = 0
                $lastReset[$v.Name] = [datetime]::MinValue
            }
            $st = $states[$v.Name]
            if ($v.State -ne 'running' -or $v.Port -le 0) { $st.LastHash = $null; $st.SameSince = $null; continue }
            if (Test-WinRmAlive $v.Port) { $st.LastHash = $null; $st.SameSince = $null; continue }
            $now = Get-Date
            $hash = Get-ScreenHash $v.Name
            $frozen = Update-FreezeState -State $st -Alive $false -Hash $hash -Now $now -FrozenMinutes $FrozenMinutes
            if ($st.SameSince) {
                Write-Log ("{0}: no WinRM and a still screen for {1:N0} min" -f $v.Name, ($now - $st.SameSince).TotalMinutes)
            }
            if (-not $frozen) { continue }
            if ((New-TimeSpan -Start $lastReset[$v.Name] -End $now).TotalMinutes -lt $CooldownMinutes) { continue }
            if ($resets[$v.Name] -ge $MaxResets) {
                Write-Log "$($v.Name): frozen again but already reset $MaxResets times: leaving it alone (check the VM and Hyper-V)."
                $lastReset[$v.Name] = $now
                continue
            }
            if ($DryRun) {
                Write-Log "$($v.Name): FROZEN (dry run, not resetting)."
            }
            else {
                Write-Log "$($v.Name): FROZEN, RESET (hard reset; it boots again by itself)."
                & $script:VBoxManage controlvm $v.Name reset 2>&1 | Out-Null
                $resets[$v.Name]++
            }
            $lastReset[$v.Name] = $now
            $st.LastHash = $null
            $st.SameSince = $null
        }
        for ($i = 0; $i -lt $IntervalSec -and -not (Test-ShouldStop); $i += 5) { Start-Sleep -Seconds 5 }
    }
    Write-Log 'Freeze watchdog stopped.'
}

if ($NoRun) { return }
if (-not (Test-Path $script:VBoxManage)) { Write-Log 'VBoxManage not found: nothing to watch.'; exit 0 }
if ($Once) { Invoke-Diagnosis } else { Invoke-Watch }
exit 0

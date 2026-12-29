#Requires -Version 5
<#
  Tests for the PowerShell side of the lab (run by CI on Linux with pwsh, and by hand on
  Windows):  pwsh -NoProfile -File tools/tests/test-powershell.ps1
    1. every .ps1 of the lab parses;
    2. the freeze watchdog's decision logic (tools/ptl-watchdog.ps1);
    3. the VMware option: edits to VMware's files and the NAT isolation ranges;
    4. lab.ps1: `up` carries on an unfinished lab, and what it says when a run stops.
  Nothing here touches VirtualBox or VMware.
#>
$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:fails = 0
$script:checks = 0

function Assert-True($cond, $name) {
    $script:checks++
    if ($cond) { Write-Host "  ok   $name" }
    else { Write-Host "  FAIL $name" -ForegroundColor Red; $script:fails++ }
}

# --- 1. syntax ---------------------------------------------------------------------------
Write-Host '== parse every .ps1 =='
$files = @(Get-ChildItem -Path $Root -Recurse -Filter *.ps1 |
           Where-Object { $_.FullName -notmatch '[\\/](\.git|\.vagrant|logs)[\\/]' })
foreach ($f in $files) {
    $errs = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$errs)
    Assert-True (-not $errs) ("parses: " + $f.FullName.Substring($Root.Length + 1))
    if ($errs) { $errs | ForEach-Object { Write-Host "       $($_.Extent.StartLineNumber): $($_.Message)" } }
}

# --- 2. watchdog logic -------------------------------------------------------------------
Write-Host '== freeze watchdog =='
. (Join-Path $Root 'tools/ptl-watchdog.ps1') -NoRun

$list = @(
    '"PTL2-GW01" {11111111-1111-1111-1111-111111111111}',
    '"PTL2-DC01" {22222222-2222-2222-2222-222222222222}',
    '"PTL-DC01" {33333333-3333-3333-3333-333333333333}',
    '"Kali Linux" {44444444-4444-4444-4444-444444444444}',
    '"ptl2-ws01" {55555555-5555-5555-5555-555555555555}')
$ptl2 = @(Get-LabVmNames -Lines $list -Prefix 'PTL2')
$ptl = @(Get-LabVmNames -Lines $list -Prefix 'PTL')
Assert-True (($ptl2 -join ',') -eq 'PTL2-GW01,PTL2-DC01,ptl2-ws01') 'PTL2 prefix picks only PTL2-* (case-insensitive)'
Assert-True (($ptl -join ',') -eq 'PTL-DC01') 'PTL prefix does not match PTL2-* nor Kali'

$info = ConvertFrom-MachineReadable @(
    'name="PTL2-DC01"', 'ostype="Windows2022_64"', 'VMState="running"',
    'Forwarding(0)="ssh,tcp,127.0.0.1,2222,,22"',
    'Forwarding(1)="winrm,tcp,127.0.0.1,55985,,5985"',
    'Forwarding(2)="winrm-ssl,tcp,127.0.0.1,55986,,5986"')
Assert-True ($info['VMState'] -eq 'running' -and $info['ostype'] -like 'Windows*') 'machine-readable parse'
Assert-True ((Get-WinRmHostPort $info) -eq 55985) 'WinRM host port = the forward to guest 5985'
Assert-True ((Get-WinRmHostPort @{ 'Forwarding(0)' = 'ssh,tcp,127.0.0.1,2222,,22' }) -eq 0) 'no WinRM forward -> 0'

function New-State { @{ LastHash = $null; SameSince = $null } }
$t0 = Get-Date '2026-01-01 10:00:00'

# Silent + a screen that never changes: frozen exactly when 10 minutes have passed.
$s = New-State
$r = @()
foreach ($m in 0..12) { $r += (Update-FreezeState -State $s -Alive $false -Hash 'AAAA' -Now $t0.AddMinutes($m) -FrozenMinutes 10) }
Assert-True (-not $r[0] -and -not $r[1]) 'first samples never freeze (need a previous identical one)'
Assert-True (-not $r[10]) 'still screen for 9 min -> not frozen yet'
Assert-True ($r[11] -and $r[12]) 'still screen for 10+ min -> frozen'

# Alive guest: never frozen even with an identical screen.
$s = New-State
$r = @(); foreach ($m in 0..30) { $r += (Update-FreezeState -State $s -Alive $true -Hash 'AAAA' -Now $t0.AddMinutes($m) -FrozenMinutes 10) }
Assert-True (-not ($r -contains $true)) 'WinRM answering -> never frozen'

# Silent but the screen keeps changing (reboot, spinner, updates): never frozen.
$s = New-State
$r = @(); foreach ($m in 0..60) { $r += (Update-FreezeState -State $s -Alive $false -Hash ("H$m") -Now $t0.AddMinutes($m) -FrozenMinutes 10) }
Assert-True (-not ($r -contains $true)) 'silent but screen changing -> never frozen'

# A change in the middle restarts the clock.
$s = New-State
$null = Update-FreezeState -State $s -Alive $false -Hash 'A' -Now $t0 -FrozenMinutes 10
$null = Update-FreezeState -State $s -Alive $false -Hash 'A' -Now $t0.AddMinutes(8) -FrozenMinutes 10
$null = Update-FreezeState -State $s -Alive $false -Hash 'B' -Now $t0.AddMinutes(9) -FrozenMinutes 10
$x = Update-FreezeState -State $s -Alive $false -Hash 'B' -Now $t0.AddMinutes(15) -FrozenMinutes 10
Assert-True (-not $x) 'a screen change restarts the frozen clock'

# A console that stays blank even after the wake key counts as a constant screen.
$s = New-State
$r = @(); foreach ($m in 0..12) { $r += (Update-FreezeState -State $s -Alive $false -Hash 'BLANK' -Now $t0.AddMinutes($m) -FrozenMinutes 10) }
Assert-True ($r[11] -and -not $r[10]) 'blank console + silent WinRM for 10 min -> frozen'
$s = New-State
$null = Update-FreezeState -State $s -Alive $false -Hash 'BLANK' -Now $t0 -FrozenMinutes 10
$null = Update-FreezeState -State $s -Alive $false -Hash 'BLANK' -Now $t0.AddMinutes(8) -FrozenMinutes 10
$null = Update-FreezeState -State $s -Alive $false -Hash 'SCREEN' -Now $t0.AddMinutes(9) -FrozenMinutes 10
Assert-True (-not (Update-FreezeState -State $s -Alive $false -Hash 'BLANK' -Now $t0.AddMinutes(15) -FrozenMinutes 10)) 'a blank console that wakes up restarts the clock'

# No screenshot (VM not ready): never frozen.
$s = New-State
$r = @(); foreach ($m in 0..30) { $r += (Update-FreezeState -State $s -Alive $false -Hash $null -Now $t0.AddMinutes($m) -FrozenMinutes 10) }
Assert-True (-not ($r -contains $true)) 'no screenshot -> never frozen'

# WinRM probe against local sockets: answers, silent, closed.
$responder = [System.Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
$responder.Start(); $portOk = $responder.LocalEndpoint.Port
$ps = [powershell]::Create()
[void]$ps.AddScript({
    param($l)
    $c = $l.AcceptTcpClient(); $st = $c.GetStream()
    $buf = New-Object byte[] 512; [void]$st.Read($buf, 0, 512)
    $resp = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 405 Method Not Allowed`r`nContent-Length: 0`r`n`r`n")
    $st.Write($resp, 0, $resp.Length); $c.Close()
}).AddArgument($responder)
$handle = $ps.BeginInvoke()
Assert-True (Test-WinRmAlive -Port $portOk -TimeoutMs 3000) 'probe: HTTP answer -> alive'
[void]$ps.EndInvoke($handle); $ps.Dispose(); $responder.Stop()

$silent = [System.Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
$silent.Start(); $portSilent = $silent.LocalEndpoint.Port
Assert-True (-not (Test-WinRmAlive -Port $portSilent -TimeoutMs 1500)) 'probe: accepts but never answers -> silent'
$silent.Stop()
Assert-True (-not (Test-WinRmAlive -Port $portSilent -TimeoutMs 1500)) 'probe: closed port -> silent'

# --- 3. VMware option --------------------------------------------------------------------
Write-Host '== VMware option =='
. (Join-Path $Root 'tools/ptl-vmware.ps1')
$join = { param($x) @($x) -join '|' }

Assert-True (-not (Test-VmwareVersion '17.0.2.1') -and (Test-VmwareVersion '17.5.0') -and (Test-VmwareVersion '25.0.0.1') -and
             (Test-VmwareVersion '26.0.0.25388281') -and (Test-VmwareVersion '31.2.0.1')) 'Workstation versions: 17.5 or newer, with no upper limit'

# Workstation 26H1+ (64-bit) and what Vagrant's utility sees. The registry is a stand-in here;
# test-vmware-windows.ps1 does it on a real Windows, with the real utility.
$realFacts = ${function:Get-VmwareFacts}
$fact = { param($v, $k = 'String') [pscustomobject]@{ Value = $v; Kind = $k } }
$new = @{ '\VMware Workstation|InstallPath' = (& $fact 'C:\VMware\'); '\VMware Workstation|ProductVersion' = (& $fact '26.0.0.1')
          '\VMnetLib\VMnetConfig\vmnet8|IPSubnetAddress' = (& $fact '192.168.77.0'); '\VMnetLib\VMnetConfig\vmnet8\NAT|UseNAT' = (& $fact 1 'DWord') }
$half = @{ Registry64 = $new; Registry32 = @{} }
function Get-VmwareFacts { param([string]$View) $half[$View] }
$native = [pscustomobject]@{ Native = $true }
$gap = Get-VmwareRegistryGap $native
Assert-True ($gap.Count -eq 5 -and $gap['|Core'].Value -eq 'VMware Workstation' -and -not (Test-VmwareVisible $native)) '26H1: Vagrant sees nothing until the setup copies it'
$half.Registry32 = $new.Clone(); $half.Registry32['|Core'] = & $fact 'VMware Workstation'
Assert-True ((Get-VmwareRegistryGap $native).Count -eq 0 -and (Test-VmwareVisible $native)) '... and everything afterwards'
$half.Registry32['\VMnetLib\VMnetConfig\vmnet8|IPSubnetAddress'] = & $fact '192.168.1.0'
Assert-True ((Get-VmwareRegistryGap $native).Count -eq 1 -and (Test-VmwareVisible $native)) '... another subnet is not a reason to stop'
$half.Registry32['\VMware Workstation|ProductVersion'] = & $fact '17.6.1.1'
Assert-True (-not (Test-VmwareVisible $native)) '... the leftovers of an older version are'
Assert-True (Test-VmwareVisible ([pscustomobject]@{ Native = $false })) 'up to 25H2 there is nothing to fix'
${function:Get-VmwareFacts} = $realFacts

$seg = @('ptl_edge=52 aa-bb', 'ptl_dmz=52 cc-dd')
Assert-True ((Get-SegmentId $seg 'ptl_edge') -eq '52 aa-bb' -and (Get-SegmentId $seg 'ptl') -eq '') 'segment ID by exact network name'

$vmx = @('.encoding = "windows-1252"', 'displayName = "kali"', 'ethernet0.present = "TRUE"', 'ethernet0.connectionType = "nat"',
         'ethernet0.vnet = "vmnet8"', 'ethernet0.addressType = "generated"', 'ethernet1.connectionType = "nat"', 'checkpoint.vmState = "kali.vmss"')
Assert-True ((& $join (Set-VmxSegment $vmx '52 aa')) -eq ('.encoding = "windows-1252"|displayName = "kali"|ethernet0.addressType = "generated"|ethernet1.connectionType = "nat"|checkpoint.vmState = "kali.vmss"|' +
             'ethernet0.present = "TRUE"|ethernet0.startConnected = "TRUE"|ethernet0.connectionType = "pvn"|ethernet0.pvnID = "52 aa"')) "Kali's .vmx: only adapter 0 moves to the LAN segment"
Assert-True ((Get-VmxValue $vmx 'checkpoint.VMSTATE') -eq 'kali.vmss' -and (Get-VmxValue $vmx 'nope') -eq '') '.vmx values, keys ignore case'

$want = 'pref.a = "1"|pref.namedPVNs0.name = "Testing"|pref.namedPVNs0.pvnID = "52 11"|pref.namedPVNs.count = "2"|pref.namedPVNs1.name = "ptl_edge"|pref.namedPVNs1.pvnID = "52 aa"'
$added = Set-NamedSegment @('pref.a = "1"', 'pref.namedPVNs.count = "1"', 'pref.namedPVNs0.name = "Testing"', 'pref.namedPVNs0.pvnID = "52 11"') 'ptl_edge' '52 aa'
Assert-True ((& $join $added) -eq $want) "VMware preferences: the segment is added next to the user's own"
Assert-True ((& $join (Set-NamedSegment $added 'ptl_edge' '52 aa')) -eq $want) 'repeating it changes nothing'
Assert-True ((& $join (Set-NamedSegment @() 'ptl_edge' '52 aa')) -eq 'pref.namedPVNs.count = "1"|pref.namedPVNs0.name = "ptl_edge"|pref.namedPVNs0.pvnID = "52 aa"') 'first segment in empty preferences'
$lib = @(Get-LibraryVms @('vmlist1.config = "C:\VM\kali one\kali.vmx"', 'vmlist1.DisplayName = "Kali Linux"', 'vmlist2.config = "folder1"', 'vmlist2.DisplayName = "My folder"'))
Assert-True ($lib.Count -eq 1 -and $lib[0].Name -eq 'Kali Linux' -and $lib[0].Path -eq 'C:\VM\kali one\kali.vmx') 'VMware library: names and paths, folders skipped'

. (Join-Path $Root 'tools/ptl-win-ip.ps1') -LabIp '10.10.10.10' -NoRun
Assert-True ((ConvertTo-AdapterMac '00:50:56:0a:bc:de') -eq '00-50-56-0A-BC-DE') 'MAC in the format Windows shows'
Assert-True ((& $join (Get-PeerRanges -Ip '192.168.80.131' -PrefixLength 24 -Allowed '192.168.80.2', '8.8.8.8')) -eq '192.168.80.3-192.168.80.130|192.168.80.132-192.168.80.253') 'NAT isolation: the other VMs, but not itself, the PC, the gateway or the DHCP server'
Assert-True ((& $join (Get-PeerRanges -Ip '172.16.4.9' -PrefixLength 22 -Allowed '172.16.4.2', '172.16.7.200')) -eq '172.16.4.3-172.16.4.8|172.16.4.10-172.16.7.199|172.16.7.201-172.16.7.253') 'NAT isolation: other subnet sizes'

# --- 4. lab.ps1 --------------------------------------------------------------------------
# In a copy of the lab and in another process: lab.ps1 moves to its folder and defines its
# own Ok/Warn/Fail.
Write-Host '== lab.ps1: carrying on, and explaining a run that stopped =='
$T = Join-Path ([IO.Path]::GetTempPath()) ("ptl-labps-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force (Join-Path $T 'tools') | Out-Null
Copy-Item (Join-Path $Root 'lab.ps1') $T
Copy-Item (Join-Path $Root 'tools/ptl-vmware.ps1'), (Join-Path $Root 'tools/diagnose.tsv') (Join-Path $T 'tools')
Set-Content -Encoding ASCII (Join-Path $T 'ssh.log') @('==> web01: Running provisioner: lab-ip (shell)...',
    'The provider for this Vagrant-managed machine is reporting that it', 'is not yet ready for SSH. Depending on your provider this can carry')
Set-Content -Encoding ASCII (Join-Path $T 'odd.log') @('something this tool has never seen', 'last line of the run')
Set-Content -Encoding ASCII (Join-Path $T 'task.log') @('fatal: [dc01]: FAILED! => {"msg": "boom"}', 'dc01 : ok=3 changed=0 unreachable=0 failed=1')
Set-Content -Encoding ASCII (Join-Path $T 'blip.log') @('fatal: [dc01]: UNREACHABLE! => {"msg": "No route to host"}', 'dc01 : ok=3 changed=0 unreachable=1 failed=0')
Set-Content -Encoding ASCII (Join-Path $T 'reset.log') @('==> web01: Running provisioner: lab-ip (shell)...', 'SSH connection was reset! This usually happens when the machine is', 'taking too long to reboot.')
Set-Content -Encoding ASCII (Join-Path $T 'adapters.log') @('An error was encountered while generating the current list of', 'available VMware adapters in use on this system.', '',
    '  Get "http://localhost:49670/api/vmnet": dial tcp [::1]:49670: connectex: No connection could be made because the target machine actively refused it.')
Set-Content -Encoding ASCII (Join-Path $T 'probe.ps1') @'
$env:PTL_LAB_PS_LIB = '1'; $env:PROFILE = 'lite'
. (Join-Path $PSScriptRoot 'lab.ps1') help
"up-new=$(Get-UpCommand)"
Set-Configured
"up-done=$(Get-UpCommand)"
"mark=$((Get-Content $ConfiguredFile -TotalCount 1).Trim())"
$env:PROFILE = 'ampliado'
"up-other=$(Get-UpCommand)"
"task-temporary=$(Test-TransientLog (Join-Path $PSScriptRoot 'task.log'))"
"blip-temporary=$(Test-TransientLog (Join-Path $PSScriptRoot 'blip.log'))"
"reset-temporary=$(Test-TransientLog (Join-Path $PSScriptRoot 'reset.log'))"
"adapters-temporary=$(Test-TransientLog (Join-Path $PSScriptRoot 'adapters.log'))"
Write-Host '#task'; Invoke-Diagnose (Join-Path $PSScriptRoot 'task.log') -Failed
Write-Host '#ssh';  Invoke-Diagnose (Join-Path $PSScriptRoot 'ssh.log') -Failed
Write-Host '#reset'; Invoke-Diagnose (Join-Path $PSScriptRoot 'reset.log') -Failed
Write-Host '#adapters'; Invoke-Diagnose (Join-Path $PSScriptRoot 'adapters.log') -Failed
Write-Host '#odd';  Invoke-Diagnose (Join-Path $PSScriptRoot 'odd.log') -Failed
Write-Host '#hand'; Invoke-Diagnose (Join-Path $PSScriptRoot 'odd.log')
'@
$exe = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$out = @(& $exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $T 'probe.ps1') 2>&1 | ForEach-Object { "$_" -replace "$([char]27)\[[0-9;]*m", '' })
function Get-Part($tag) { $on = $false; $out | ForEach-Object { if ($_ -match '^#') { $on = ($_ -eq "#$tag") } elseif ($on) { $_ } } }
Assert-True ($out -contains 'up-new=vagrant up --provision') 'a lab that has not finished its configuration: up configures again the VMs that exist'
Assert-True (($out -contains 'up-done=vagrant up') -and ($out -contains 'mark=lite')) 'once it has finished (written down with its profile), up only starts the lab'
Assert-True ($out -contains 'up-other=vagrant up --provision') 'another profile still has to be configured'
Assert-True (($out -contains 'task-temporary=False') -and ($out -contains 'blip-temporary=True')) "a task that failed is not taken for a VM that did not answer (the summary's unreachable=0)"
$task = @(Get-Part 'task')
Assert-True ((@($task -match 'stopped on an error').Count -eq 1) -and (@($task -match 'stopped answering').Count -eq 0)) '... nor explained as one'
$ssh = @(Get-Part 'ssh')
Assert-True (@($ssh -match 'could not find the address of a VM').Count -eq 1) 'a VM whose address Vagrant cannot find is explained'
Assert-True ((@($ssh -match ': \.\\lab\.ps1 status').Count -eq 1) -and (@($ssh -match 'and the lab works around it').Count -eq 1)) 'commands in the advice are spelled for this wrapper, and the word lab is left alone'
$reset = @(Get-Part 'reset')
Assert-True (($out -contains 'reset-temporary=True') -and (@($reset -match 'stopped answering over SSH').Count -eq 1) -and (@($reset -match 'vagrant destroy -f <vm>, then \.\\lab\.ps1 up').Count -eq 1)) 'a VM that dropped its SSH session gets another try, and is explained with what to do if it is damaged'
$adapters = @(Get-Part 'adapters')
Assert-True (($out -contains 'adapters-temporary=True') -and (@($adapters -match 'did not answer when Vagrant asked for its networks').Count -eq 1) -and (@($adapters -match 'it is temporary, and nothing in the lab has changed').Count -eq 1)) 'VMware not answering Vagrant about its networks gets another try, and is explained as temporary'
$odd = @(Get-Part 'odd')
Assert-True ((@($odd -match 'last line of the run').Count -eq 1) -and (@($odd -match 'No errors found').Count -eq 0)) "a failure it does not know shows the end of the run, not 'no errors'"
Assert-True (@((Get-Part 'hand') -match 'No errors found').Count -eq 1) 'asked by hand about a clean log, it still says there are none'

# Snapshot and reset, with a vagrant that only writes down what it is asked and says
# whether the lab exists.
$bin = Join-Path $T 'bin'; New-Item -ItemType Directory -Force $bin | Out-Null
$calls = Join-Path $T 'calls.txt'
if ($PSVersionTable.PSEdition -eq 'Desktop' -or $IsWindows) {
    Set-Content -Encoding ASCII (Join-Path $bin 'vagrant.cmd') @('@echo off', '>>"%PTL_TEST_CALLS%" echo %*',
        'if "%1 %2"=="status --machine-readable" ( echo 1,web01,state,%PTL_TEST_STATE%& echo 1,gw01,state,%PTL_TEST_STATE%& exit /b 0 )',
        'if "%1 %2"=="up --no-provision" exit /b %PTL_TEST_UPRC%', 'exit /b 0')
} else {
    Set-Content -Encoding ASCII (Join-Path $bin 'vagrant') @('#!/bin/sh', 'echo "$*" >> "$PTL_TEST_CALLS"', 'case "$1 $2" in',
        '  "status --machine-readable") for vm in web01 gw01; do echo "1,$vm,state,$PTL_TEST_STATE"; done ;;',
        '  "up --no-provision") exit "$PTL_TEST_UPRC" ;;', 'esac', 'exit 0')
    chmod +x (Join-Path $bin 'vagrant')
}
function Invoke-Lab($command, $state, $uprc = '0') {
    $env:PTL_TEST_CALLS = $calls; $env:PTL_TEST_STATE = $state; $env:PTL_TEST_UPRC = $uprc
    Set-Content -Encoding ASCII $calls ''
    $old = $env:PATH; $env:PATH = $bin + [IO.Path]::PathSeparator + $old
    try { $text = @(& $exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $T 'lab.ps1') $command 2>&1 | ForEach-Object { "$_" }); $rc = $LASTEXITCODE }
    finally { $env:PATH = $old }
    $asked = @(Get-Content $calls | ForEach-Object { "$_".Trim() } | Where-Object { $_ -and $_ -notmatch '^status' }) -join ';'
    [pscustomobject]@{ Rc = $rc; Asked = $asked; Text = $text }
}
$r = Invoke-Lab 'snapshot' 'running'
Assert-True ($r.Rc -eq 0 -and $r.Asked -eq 'halt;snapshot save -f clean;up --no-provision web01 gw01') 'snapshot: stop, save, start the same VMs again'
$r = Invoke-Lab 'snapshot' 'not_created'
Assert-True ($r.Rc -eq 1 -and $r.Asked -eq '') "snapshot with no lab does nothing (a bare 'vagrant up' would create one)"
$r = Invoke-Lab 'snapshot' 'running' '1'
Assert-True ($r.Rc -eq 1 -and @($r.Text -match 'did not start again').Count -eq 1) 'snapshot saved but the lab did not start again: it fails and says how to start it'
$r = Invoke-Lab 'reset' 'running'
Assert-True ($r.Rc -eq 0 -and $r.Asked -eq 'snapshot restore --no-provision web01 clean;snapshot restore --no-provision gw01 clean') 'reset: every VM goes back to the snapshot'
$r = Invoke-Lab 'reset' 'not_created'
Assert-True ($r.Rc -eq 1 -and $r.Asked -eq '') 'reset with no lab says so'
Remove-Item $T -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ''
if ($script:fails) { Write-Host "$script:fails of $script:checks checks FAILED" -ForegroundColor Red; exit 1 }
Write-Host "All $script:checks checks passed" -ForegroundColor Green
exit 0   # (the last command run above, lab.ps1 with no lab, ended in 1: that is not this script's result)

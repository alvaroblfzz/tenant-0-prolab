#Requires -Version 5
<#
  Tests for the PowerShell side of the lab (run by CI on Linux with pwsh, and by hand on
  Windows):  pwsh -NoProfile -File tools/tests/test-powershell.ps1
    1. every .ps1 of the lab parses;
    2. the freeze watchdog's decision logic (tools/ptl-watchdog.ps1);
    3. the VMware option: edits to VMware's files and the NAT isolation ranges.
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

Write-Host ''
if ($script:fails) { Write-Host "$script:fails of $script:checks checks FAILED" -ForegroundColor Red; exit 1 }
Write-Host "All $script:checks checks passed" -ForegroundColor Green

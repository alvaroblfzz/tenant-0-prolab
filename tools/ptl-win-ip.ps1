#Requires -Version 5
<#
  Tenant 0 — force this Windows host's static lab IP and keep it across reboots.

  Run by Vagrant over its own WinRM/NAT channel (10.0.2.x), which does NOT depend on the
  lab NIC, so it works even when the lab IP is missing. In the no-WSL model the in-guest
  controller (gw01) reaches the Windows hosts over their LAB IPs, so those IPs must be up
  before gw01 provisions. Two box quirks get in the way:
    * some gusztavvargadr builds (e.g. windows-server 2611) do not apply the Vagrant
      private_network IP, leaving the lab NIC in APIPA (169.254.x.x); and
    * the boxes can reset the lab NIC on the reboots the domain join triggers, so a host
      that was fine during the first pass drops to APIPA afterwards (this is what left
      ws01 unreachable right after it joined the domain).
  An Ansible-side fix from gw01 cannot help, because gw01 needs the lab IP to connect in
  the first place. So this script sets the IP now AND installs a startup task that
  re-asserts it on every boot, with no external controller.

  Idempotent (a correct IP is left alone -> native host / CI / manual lab untouched) and
  best-effort (wrapped in try/catch, always exits 0, so it never fails provisioning: even
  if the startup-task registration is refused, the IP is still set for this boot).

  On VMware the Vagrantfile adds two options:
    -LabMac      the lab NIC's fixed MAC, so the NIC is recognised by it and not guessed;
    -IsolateNat  on VirtualBox every VM has a private NAT, on VMware all of them share ONE
                 NAT network (vmnet8). Without this, a player who owns WEB01 could reach the
                 domain controller directly and skip the pivots. It blocks inbound traffic
                 from the other VMs of that network (the host, the gateway and the DHCP
                 server still work), and keeps the NAT address out of the domain DNS.

  -NoRun  only define the functions (used by the tests)
#>
param(
    [Parameter(Mandatory = $true)][string]$LabIp,
    [int]$Prefix = 24,
    [string]$LabMac = '',
    [switch]$IsolateNat,
    [switch]$NoRun
)

# 00:50:56:aa:bb:cc -> 00-50-56-AA-BB-CC (how Get-NetAdapter shows it)
function ConvertTo-AdapterMac {
    param([string]$Mac)
    ($Mac -replace '[^0-9A-Fa-f]', '').ToUpper() -replace '(..)(?=.)', '$1-'
}

# The addresses of $Ip's subnet that belong to other VMs, as "first-last" ranges for the
# firewall: everything but this VM, the first host (the PC), the last one (VMware's DHCP
# server) and the $Allowed ones (gateway, DNS).
function Get-PeerRanges {
    param([string]$Ip, [int]$PrefixLength, [string[]]$Allowed = @())
    $toInt = {
        param($a)
        $b = [Net.IPAddress]::Parse($a).GetAddressBytes(); [Array]::Reverse($b)
        [int64][BitConverter]::ToUInt32($b, 0)
    }
    $toIp = {
        param($n)
        $b = [BitConverter]::GetBytes([uint32]$n); [Array]::Reverse($b)
        ([Net.IPAddress]$b).ToString()
    }
    $size = [int64][Math]::Pow(2, 32 - $PrefixLength)
    $own = & $toInt $Ip
    $net = $own - ($own % $size)
    $keep = @($own, ($net + 1), ($net + $size - 2))
    foreach ($a in $Allowed) {
        if ($a -match '^\d+\.\d+\.\d+\.\d+$') {
            $n = & $toInt $a
            if ($n -gt $net -and $n -lt $net + $size) { $keep += $n }
        }
    }
    $start = $net + 1
    foreach ($k in @($keep | Sort-Object -Unique) + ($net + $size - 1)) {
        if ($k -gt $start) { '{0}-{1}' -f (& $toIp $start), (& $toIp ($k - 1)) }
        $start = $k + 1
    }
}

function Set-LabIp {
    param([string]$Ip, [int]$Pfx, [string]$Mac)
    # Already present -> nothing to do (native host / CI / manual lab stay untouched).
    $have = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.IPAddress -eq $Ip }
    if ($have) { return $false }
    # The lab NIC is the one that is neither the Vagrant NAT (always 10.0.2.x) nor
    # loopback. When the box skips the IP it sits in APIPA (169.254.x.x): pick it by that
    # trail first, else by elimination.
    # On VMware its MAC is known, so nothing has to be guessed.
    $nic = $null
    if ($Mac) {
        $nic = Get-NetAdapter -ErrorAction SilentlyContinue |
               Where-Object { $_.MacAddress -eq (ConvertTo-AdapterMac $Mac) } |
               Select-Object -First 1 -Property @{ n = 'InterfaceAlias'; e = { $_.Name } }
        if (-not $nic) { throw "no network adapter has the lab MAC $Mac" }
    }
    if (-not $nic) {
        $nic = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
               Where-Object { $_.IPAddress -like '169.254.*' } | Select-Object -First 1
    }
    if (-not $nic) {
        $nic = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
               Where-Object { $_.IPAddress -notlike '10.0.2.*' -and $_.IPAddress -ne '127.0.0.1' -and $_.InterfaceAlias -notlike '*Loopback*' } |
               Select-Object -First 1
    }
    if (-not $nic) { return $false }
    $alias = $nic.InterfaceAlias
    Set-NetIPInterface -InterfaceAlias $alias -Dhcp Disabled -ErrorAction SilentlyContinue
    Remove-NetIPAddress -InterfaceAlias $alias -AddressFamily IPv4 -Confirm:$false -ErrorAction SilentlyContinue
    New-NetIPAddress -InterfaceAlias $alias -IPAddress $Ip -PrefixLength $Pfx -ErrorAction Stop | Out-Null
    return $true
}

# VMware only: no traffic from the other VMs over the shared NAT network (see the header).
function Set-NatIsolation {
    param([string]$Mac)
    $labMac = ConvertTo-AdapterMac $Mac
    $nat = $null
    for ($i = 0; $i -lt 60 -and -not $nat; $i++) {   # at boot, wait for the NAT's DHCP lease
        if ($i) { Start-Sleep -Seconds 3 }
        $nat = Get-NetIPConfiguration -ErrorAction SilentlyContinue |
               Where-Object { $_.NetAdapter.MacAddress -ne $labMac -and $_.IPv4DefaultGateway -and $_.IPv4Address } |
               Select-Object -First 1
    }
    if (-not $nat) { Write-Host '[PTL] no NAT address found: nothing to isolate'; return }
    $addr = $nat.IPv4Address | Select-Object -First 1
    $allowed = @($nat.IPv4DefaultGateway.NextHop) + @($nat.DNSServer.ServerAddresses)
    $peers = @(Get-PeerRanges -Ip $addr.IPAddress -PrefixLength $addr.PrefixLength -Allowed $allowed)
    # New rule first, old one out after: the VM is never left open in between.
    $old = @(Get-NetFirewallRule -Group 'Tenant 0 lab' -ErrorAction SilentlyContinue)
    New-NetFirewallRule -DisplayName 'Tenant 0 lab: block other VMs on the management (NAT) network' `
        -Group 'Tenant 0 lab' -Direction Inbound -Action Block -Profile Any -RemoteAddress $peers -ErrorAction Stop | Out-Null
    if ($old) { $old | Remove-NetFirewallRule -ErrorAction SilentlyContinue }
    Set-DnsClient -InterfaceIndex $nat.InterfaceIndex -RegisterThisConnectionsAddress $false -ErrorAction SilentlyContinue
    Disable-NetAdapterBinding -Name $nat.InterfaceAlias -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue
    if (Get-NetFirewallProfile | Where-Object { "$($_.Enabled)" -eq 'False' }) {
        Write-Host '[PTL] WARNING: a Windows Firewall profile is off, so the NAT network is not isolated (lab verify checks it)'
    }
    Write-Host "[PTL] $($addr.IPAddress): no traffic from the other VMs of the NAT network"
}

if ($NoRun) { return }

try {
    # Persist a copy so the startup task still has the script after Vagrant's temp copy is gone.
    $dir = Join-Path $env:ProgramData 'PTL'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $self = Join-Path $dir 'ptl-win-ip.ps1'
    if ($PSCommandPath -and (Test-Path $PSCommandPath)) {
        Copy-Item -Path $PSCommandPath -Destination $self -Force -ErrorAction SilentlyContinue
    }
    # Install/refresh a startup task that re-asserts the IP on every boot (survives the
    # reboots the domain join triggers, with no external controller needed).
    if (Test-Path $self) {
        $arg = '-NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -LabIp {1} -Prefix {2}' -f $self, $LabIp, $Prefix
        if ($LabMac) { $arg += " -LabMac $LabMac" }
        if ($IsolateNat) { $arg += ' -IsolateNat' }
        $action    = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $arg
        $trigger   = New-ScheduledTaskTrigger -AtStartup
        $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        Register-ScheduledTask -TaskName 'PTL-LabIP' -Action $action -Trigger $trigger -Principal $principal -Force -ErrorAction SilentlyContinue | Out-Null
    }
    # Never let the console go dark or the guest sleep. Windows blanks the display of an
    # idle VM (10 min on the desktop, 1 min on the lock screen) and then VBoxManage cannot
    # screenshot it, which blinds the freeze watchdog (tools/ptl-watchdog.ps1); sleeping
    # would also drop the VM off the network. All best-effort: a refused setting is skipped.
    try {
        foreach ($setting in 'monitor-timeout-ac', 'monitor-timeout-dc', 'standby-timeout-ac',
                             'standby-timeout-dc', 'hibernate-timeout-ac', 'hibernate-timeout-dc') {
            & powercfg.exe /change $setting 0 *> $null
        }
        # "Console lock display off timeout" (hidden setting; the lock/logon screen)
        & powercfg.exe /setacvalueindex SCHEME_CURRENT SUB_VIDEO 8EC4B3A5-6868-48c2-BE75-4F3044BE88A7 0 *> $null
        & powercfg.exe /setdcvalueindex SCHEME_CURRENT SUB_VIDEO 8EC4B3A5-6868-48c2-BE75-4F3044BE88A7 0 *> $null
        & powercfg.exe /setactive SCHEME_CURRENT *> $null
    }
    catch { Write-Host "[PTL] power settings: non-fatal error: $($_.Exception.Message)" }
    # Apply it now.
    $changed = Set-LabIp -Ip $LabIp -Pfx $Prefix -Mac $LabMac
    if ($changed) { Write-Host "[PTL] forced lab IP $LabIp" }
    else { Write-Host "[PTL] lab IP $LabIp already set (or no lab NIC to fix)" }
    if ($IsolateNat) { Set-NatIsolation -Mac $LabMac }
}
catch {
    Write-Host "[PTL] lab IP guard: non-fatal error: $($_.Exception.Message)"
}
exit 0

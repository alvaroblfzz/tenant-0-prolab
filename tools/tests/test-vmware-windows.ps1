#Requires -Version 5
#Requires -RunAsAdministrator
<#
  The Windows half of the VMware option, on a real Windows and with the real Vagrant VMware
  Utility, but without VMware: it fakes the registry and the files of a Workstation 26H1 and
  checks that `lab setup vmware` makes the utility find it, and that a VM is still found
  after its name changes (where the utility has no answer and Vagrant would stop).

  It writes to the registry, installs the utility and adds a firewall rule: only for a
  throw-away machine (GitHub's runners). It refuses to run anywhere else.
#>
$ErrorActionPreference = 'Stop'
if ($env:CI -ne 'true') { Write-Host 'Only for CI: this test changes the registry and installs a service.'; exit 1 }
$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $Root 'tools\ptl-vmware.ps1')
if (Get-VmwareInstall) { Write-Host 'There is a VMware Workstation on this computer: not touching it.'; exit 1 }

$script:fails = 0
function Assert-True($ok, $what) {
    if ($ok) { Write-Host "  ok   $what" } else { Write-Host "  FAIL $what" -ForegroundColor Red; $script:fails++ }
}

Write-Host "== Workstation 26H1, as its installer leaves it (PowerShell $($PSVersionTable.PSVersion)) =="
$dir = 'C:\Program Files\VMware\VMware Workstation\'
New-Item -ItemType Directory -Force "${dir}x64", "$env:ProgramData\VMware" | Out-Null
foreach ($f in 'vmrun.exe', 'vnetlib.exe', 'vmware.exe', 'x64\vmware-vmx.exe') { Copy-Item "$env:SystemRoot\System32\hostname.exe" "$dir$f" }
$hklm = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', 'Registry64')
$set = { param($sub, $name, $value) $k = $hklm.CreateSubKey("$VmwareKey$sub"); $k.SetValue($name, $value); $k.Close() }
& $set '' 'Core' 'VMware Workstation'
& $set '\VMware Workstation' 'InstallPath' $dir
& $set '\VMware Workstation' 'ProductVersion' '26.0.0.25388281'
foreach ($n in @('vmnet1', '192.168.44.0', 0), @('vmnet8', '192.168.77.0', 1)) {
    $net = "\VMnetLib\VMnetConfig\$($n[0])"
    & $set $net 'IPSubnetAddress' $n[1]
    & $set $net 'IPSubnetMask' '255.255.255.0'
    & $set "$net\DHCP" 'UseDHCP' 1
    if ($n[2]) { & $set "$net\NAT" 'UseNAT' 1 }
}
@('lease 192.168.77.131 {', "`tstarts 2 2026/12/22 18:00:00;", "`tends 2 2036/12/22 18:30:00;",
  "`thardware ethernet 00:0c:29:aa:bb:cc;", "`tclient-hostname `"gw01`";", '}') | Set-Content -Encoding ascii "$env:ProgramData\VMware\vmnetdhcp.leases"

$msi = Join-Path $env:TEMP 'vmware-utility.msi'
$ProgressPreference = 'SilentlyContinue'
Invoke-WebRequest -UseBasicParsing -Uri $VmwareUtilityUrl -OutFile $msi
Assert-True ((Get-FileHash -Algorithm SHA256 $msi).Hash -eq $VmwareUtilitySha256) 'the utility downloads and is the published one'
$install = { (Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /qn /norestart" -Wait -PassThru).ExitCode }

$vmw = Get-VmwareInstall
Assert-True ($vmw -and $vmw.Native -and $vmw.Version -eq [version]'26.0.0.25388281' -and (Test-VmwareVersion $vmw.Version)) 'the lab finds it and accepts the version'
$code = & $install
Assert-True ($code -eq 1603 -and -not (Get-VmwareUtilityService)) "without the fix, the utility refuses to install (code $code)"

Write-Host '== after the fix =='
Assert-True (-not (Test-VmwareVisible $vmw)) 'the lab knows that Vagrant does not see it'
$left = @(Repair-VmwareRegistry $vmw)
Assert-True ($left.Count -eq 0 -and (Test-VmwareVisible $vmw) -and (Get-VmwareRegistryGap $vmw).Count -eq 0) "fixed ($($left.Count) values could not be written)"
Assert-True ((Get-VmwareInstall).Native) 'the lab still knows which one is the real one'
$code = & $install
$svc = Get-VmwareUtilityService
Assert-True ($code -eq 0 -and $svc) "the utility installs (code $code), and the lab finds its service"
Restart-Service $svc.Name
Assert-True ((Get-VmwareUtilityService).Status -eq 'Running') 'its service runs'

# Ask it what the Vagrant plugin asks before and during `vagrant up`. In Python, which the
# runner has: Windows PowerShell can't use the utility's PEM client certificate.
$client = Join-Path $env:TEMP 'ask-utility.py'
@'
import http.client, json, os, ssl, sys, time
certs = os.path.join(os.environ["ProgramData"], "HashiCorp", "vagrant-vmware-desktop", "certificates", "vagrant-utility.client.")
ctx = ssl._create_unverified_context()   # its certificate is self-signed, and it is this same PC
ctx.load_cert_chain(certs + "crt", certs + "key")
headers = {"X-Requested-With": "Vagrant", "Origin": "https://127.0.0.1:9922", "Content-Type": "application/json"}
for wait in (1, 2, 4, 8, 0):   # it has just been started
    try:
        c = http.client.HTTPSConnection("127.0.0.1", 9922, context=ctx, timeout=10)
        c.request(sys.argv[1], sys.argv[2], headers=headers)
        r = c.getresponse()
        break
    except OSError:
        if not wait: raise
        time.sleep(wait)
body = r.read().decode()
print(json.dumps({"Status": r.status, "Body": json.loads(body) if body.strip() else None}))
'@ | Set-Content -Encoding ascii $client
function Invoke-Utility($method, $path) { python $client $method $path | ConvertFrom-Json }
$r = Invoke-Utility GET '/vmware/info'
Assert-True ($r.Body.version -eq '26.0.0') "version: $($r.Body.version)"
$r = Invoke-Utility GET '/vmnet'
$nat = @($r.Body.vmnets | Where-Object { $_.type -eq 'nat' })
Assert-True ($nat.Count -eq 1 -and $nat[0].name -eq 'vmnet8' -and $nat[0].dhcp -eq 'yes' -and $nat[0].subnet -eq '192.168.77.0') 'the NAT network'
Assert-True ((Invoke-Utility GET '/vmnet/vmnet8/dhcplease/00:0c:29:aa:bb:cc').Body.ip -eq '192.168.77.131') "a VM's address"
# A VM that has just been renamed keeps, for half an hour, the lease it got under its old
# name. The utility then has no answer for it, which is what stops `vagrant up` at the first
# Linux VM, and the lab's own lookup (tools\ptl-vmware-lease.rb) has one.
$renamed = '00:0c:29:dd:ee:ff'
foreach ($h in @('vagrant', '18:00:00', '18:30:00'), @('web01', '18:02:00', '18:32:00')) {
    @('lease 192.168.77.140 {', "`tstarts 2 2026/12/22 $($h[1]);", "`tends 2 2036/12/22 $($h[2]);",
      "`thardware ethernet $renamed;", "`tclient-hostname `"$($h[0])`";", '}') | Add-Content -Encoding ascii "$env:ProgramData\VMware\vmnetdhcp.leases"
}
$r = Invoke-Utility GET "/vmnet/vmnet8/dhcplease/$renamed"
Assert-True (-not $r.Body.ip) "a renamed VM: the utility has no address for it (HTTP $($r.Status): $($r.Body.message))"
Push-Location $Root
$ours = "$(ruby -e "require './tools/ptl-vmware-lease'; print PtlVmwareLease.from_files('vmnet8', '$renamed')")"
Pop-Location
Assert-True ($ours -eq '192.168.77.140') "... and the lab finds it in the same lease file: $ours"
Assert-True ((Invoke-Utility GET '/vmnet/vmnet8/dhcplease/00:0c:29:aa:bb:cc').Body.ip -eq '192.168.77.131') 'the utility still answers for the other VMs'
Assert-True ((Invoke-Utility GET '/vmnet/vmnet8/portforward').Status -eq 200) 'the list of forwarded ports'
Assert-True ((Invoke-Utility DELETE '/portforwards').Status -eq 204) 'its clean-up'
Assert-True ((Invoke-Utility POST '/vmnet/verify').Status -eq 204) 'the check of the networks'

Write-Host '== isolation on the shared NAT network (tools\ptl-win-ip.ps1) =='
. (Join-Path $Root 'tools\ptl-win-ip.ps1') -LabIp '10.10.10.10' -NoRun
foreach ($i in 1, 2) { Set-NatIsolation -Mac '00:50:56:00:00:01' }
$rules = @(Get-NetFirewallRule -Group 'Tenant 0 lab')
$ranges = @($rules | Get-NetFirewallAddressFilter | ForEach-Object { $_.RemoteAddress })
Assert-True ($rules.Count -eq 1 -and "$($rules[0].Action) $($rules[0].Direction) $($rules[0].Enabled)" -eq 'Block Inbound True') 'one firewall rule, also after running it twice'
Assert-True ($ranges.Count -ge 1 -and -not ($ranges | Where-Object { $_ -notmatch '^\d+(\.\d+){3}(-\d+(\.\d+){3})?$' })) "it blocks: $($ranges -join ', ')"

Write-Host ''
if ($script:fails) { Write-Host "$script:fails checks FAILED" -ForegroundColor Red; exit 1 }
Write-Host 'All checks passed' -ForegroundColor Green

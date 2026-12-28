#Requires -Version 5
<#
  Tenant 0 - VMware Workstation support for lab.ps1 and tools\setup-windows.ps1 (Windows).
  Only functions: dot-source it. The ones that work on text (.vmx, preferences.ini,
  inventory.vmls) take and return lines, so tools/tests/test-powershell.ps1 covers them
  without VMware.

  The lab networks are LAN segments ("pvn" in a .vmx): networks that exist only between the
  VMs carrying the same ID, like VirtualBox's internal networks. The Vagrantfile derives the
  IDs and writes them to .vagrant\ptl\vmware-segments.txt.
#>

$VmwareUtilityVersion = '1.0.24'
$VmwareUtilityUrl = "https://releases.hashicorp.com/vagrant-vmware-utility/$VmwareUtilityVersion/vagrant-vmware-utility_${VmwareUtilityVersion}_windows_amd64.msi"
$VmwareUtilitySha256 = '8ee7bea062d7552a484b7d9ade369744e5cd9ab1b55eed8b7bd35a1b006666d6'
$VmwareDownloadPage = 'https://knowledge.broadcom.com/external/article?articleNumber=368734'

# --- text helpers (covered by tests) -----------------------------------------------------

# 17.5 or newer: the boxes use virtual hardware 21. There is no upper limit (see "Workstation
# 26H1 and newer" below).
function Test-VmwareVersion { param([version]$Version) $Version -ge [version]'17.5' }

# "ptl_edge=52 aa ... -bb ..." lines -> the ID of one network ('' when it is not there)
function Get-SegmentId {
    param([string[]]$Lines, [string]$Name)
    foreach ($l in $Lines) {
        $k, $v = $l -split '=', 2
        if ($k -eq $Name -and $v) { return $v.Trim() }
    }
    ''
}

# Value of one key of a .vmx / preferences.ini ('' when missing); keys ignore case.
function Get-VmxValue {
    param([string[]]$Lines, [string]$Key)
    foreach ($l in $Lines) {
        if ($l -match '^\s*(?<k>[^=\s]+)\s*=\s*"(?<v>.*)"\s*$' -and $Matches['k'] -eq $Key) { return $Matches['v'] }
    }
    ''
}

# A .vmx with its first adapter (ethernet0) moved to the LAN segment $Id. The rest is kept.
function Set-VmxSegment {
    param([string[]]$Lines, [string]$Id)
    $Lines | Where-Object { $_ -notmatch '^\s*ethernet0\.(present|startConnected|connectionType|vnet|pvnID)\s*=' }
    'ethernet0.present = "TRUE"'
    'ethernet0.startConnected = "TRUE"'
    'ethernet0.connectionType = "pvn"'
    "ethernet0.pvnID = `"$Id`""
}

# preferences.ini with the LAN segment registered under its name, so the Workstation window
# shows it (Settings > Network Adapter > LAN segment) instead of an empty choice.
function Set-NamedSegment {
    param([string[]]$Lines, [string]$Name, [string]$Id)
    $Lines = @($Lines | Where-Object { $null -ne $_ })
    $count = 0
    $slot = -1
    foreach ($l in $Lines) {
        if ($l -match '^\s*pref\.namedPVNs(?<n>\d+)\.name\s*=\s*"(?<v>.*)"') {
            $n = [int]$Matches['n']
            if ($n -ge $count) { $count = $n + 1 }
            if ($Matches['v'] -eq $Name) { $slot = $n }
        }
    }
    if ($slot -lt 0) { $slot = $count; $count++ }
    $Lines | Where-Object { $_ -notmatch "^\s*pref\.namedPVNs(\.count|$slot\.(name|pvnID))\s*=" }
    "pref.namedPVNs.count = `"$count`""
    "pref.namedPVNs$slot.name = `"$Name`""
    "pref.namedPVNs$slot.pvnID = `"$Id`""
}

# inventory.vmls (Workstation's library) -> objects with Name and Path (.vmx)
function Get-LibraryVms {
    param([string[]]$Lines)
    $vms = @{}
    foreach ($l in $Lines) {
        if ($l -match '^\s*vmlist(?<n>\d+)\.(?<k>config|DisplayName)\s*=\s*"(?<v>.*)"\s*$') {
            $n = [int]$Matches['n']
            if (-not $vms.ContainsKey($n)) { $vms[$n] = @{} }
            $vms[$n][$Matches['k'].ToLower()] = $Matches['v']
        }
    }
    foreach ($n in $vms.Keys | Sort-Object) {
        $v = $vms[$n]
        if ("$($v['config'])" -like '*.vmx') { [pscustomobject]@{ Name = "$($v['displayname'])"; Path = $v['config'] } }
    }
}

# --- this PC -------------------------------------------------------------------------------

# --- Workstation 26H1 and newer
# Up to 25H2 Workstation is a 32-bit program and keeps its settings in the 32-bit half of the
# registry (WOW6432Node). From 26H1 on it is 64-bit and uses the other half, but Vagrant's
# utility (1.0.24, the latest) only looks at the 32-bit one, so it says that VMware is not
# installed (github.com/hashicorp/vagrant-vmware-desktop/issues/177). The fix, applied by
# `lab setup vmware`: copy there what the utility reads. It is enough because the lab only
# asks the utility to look things up: it never writes VMware's settings (that is also why the
# Vagrantfile forwards no ports on VMware). A 32-bit Workstation installed later finds what
# any older version would have left, and overwrites it.

$VmwareKey = 'SOFTWARE\VMware, Inc.'

# What the utility reads, from one half of the registry (Registry64 or Registry32):
# 'subkey|name' -> Value and Kind. The networks are read whole.
function Get-VmwareFacts {
    param([string]$View)
    $facts = @{}
    $hklm = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', $View)
    $todo = New-Object System.Collections.Queue
    $todo.Enqueue(@('', @('Core')))
    $todo.Enqueue(@('\VMware Workstation', @('InstallPath', 'ProductVersion')))
    $todo.Enqueue(@('\VMnetLib\VMnetConfig', $null))   # $null = every value, and its subkeys
    while ($todo.Count) {
        $sub, $names = $todo.Dequeue()
        $k = $hklm.OpenSubKey($VmwareKey + $sub)
        if (-not $k) { continue }
        foreach ($n in $k.GetValueNames()) {
            if ($names -and $n -notin $names) { continue }
            $facts["$sub|$n"] = [pscustomobject]@{ Value = $k.GetValue($n, $null, 'DoNotExpandEnvironmentNames'); Kind = $k.GetValueKind($n) }
        }
        if (-not $names) { foreach ($c in $k.GetSubKeyNames()) { $todo.Enqueue(@("$sub\$c", $null)) } }
        $k.Close()
    }
    $hklm.Close()
    $facts
}

# Installed Workstation: Path, Vmrun, Version and Native (its settings are in the 64-bit half);
# $null when there is none. If both halves have one (an upgrade leaves the old data behind),
# the newest that is really on disk wins.
function Get-VmwareInstall {
    $best = $null
    foreach ($view in 'Registry64', 'Registry32') {
        $f = Get-VmwareFacts $view
        $path = $f['\VMware Workstation|InstallPath'].Value
        $version = $f['\VMware Workstation|ProductVersion'].Value -as [version]
        if (-not $path -or -not $version) { continue }
        $vmrun = Join-Path $path 'vmrun.exe'
        if (-not (Test-Path -LiteralPath $vmrun)) { continue }
        if ($best -and $version -le $best.Version) { continue }
        $best = [pscustomobject]@{ Path = $path; Vmrun = $vmrun; Version = $version; Native = ($view -eq 'Registry64') }
    }
    $best
}

# What the utility would miss or read out of date: 'subkey|name' -> right Value and Kind.
# Empty when there is nothing to fix.
function Get-VmwareRegistryGap {
    param($Install)
    $gap = @{}
    if (-not $Install -or -not $Install.Native) { return $gap }
    $real = Get-VmwareFacts 'Registry64'
    if (-not $real.ContainsKey('|Core')) { $real['|Core'] = [pscustomobject]@{ Value = 'VMware Workstation'; Kind = 'String' } }
    $seen = Get-VmwareFacts 'Registry32'
    foreach ($id in $real.Keys) {
        if (-not $seen.ContainsKey($id) -or "$($seen[$id].Value)" -ne "$($real[$id].Value)") { $gap[$id] = $real[$id] }
    }
    $gap
}

# Writes it (administrator). Returns the values that could not be written.
function Repair-VmwareRegistry {
    param($Install)
    $gap = Get-VmwareRegistryGap $Install
    $hklm = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', 'Registry32')
    foreach ($id in $gap.Keys) {
        $sub, $name = $id -split '\|', 2
        try {
            $k = $hklm.CreateSubKey($VmwareKey + $sub)
            $k.SetValue($name, $gap[$id].Value, $gap[$id].Kind)
            $k.Close()
        } catch { $id }
    }
    $hklm.Close()
}

# Will the utility find this Workstation? (always, up to 25H2). It needs the program and the
# NAT network; the rest of the networks is copied too, but nothing depends on it.
function Test-VmwareVisible {
    param($Install)
    -not ((Get-VmwareRegistryGap $Install).Keys | Where-Object { $_ -match '^\|Core$|^\\VMware Workstation\||\\NAT\|UseNAT$' })
}

# (its Windows service is not called like the program)
function Get-VmwareUtilityService { Get-Service -Name 'VagrantVMware' -ErrorAction SilentlyContinue }

function Test-VmwarePlugin { [bool](vagrant plugin list 2>$null | Select-String -SimpleMatch 'vagrant-vmware-desktop' -Quiet) }

# VMware's text files declare their own encoding. Latin-1 maps every byte to one character
# and back, so whatever is not edited comes out identical.
$VmwareTextEncoding = [Text.Encoding]::GetEncoding(28591)
function Read-VmwareText { param([string]$Path) [IO.File]::ReadAllLines($Path, $VmwareTextEncoding) }
function Write-VmwareText { param([string]$Path, [string[]]$Lines) [IO.File]::WriteAllLines($Path, $Lines, $VmwareTextEncoding) }

function Get-KaliCandidates {
    param([string]$Prefix)
    $inv = Join-Path $env:APPDATA 'VMware\inventory.vmls'
    if (Test-Path $inv) { Get-LibraryVms (Read-VmwareText $inv) | Where-Object { $_.Name -notlike "$Prefix-*" } }
}

# Plugs one of the user's VMs (display name or .vmx path) into the lab's edge network.
# Returns '' when done, or the reason it could not.
function Connect-VmwareKali {
    param([string]$Vm, [string]$EdgeNet, [string]$SegmentsFile, [string]$Prefix)
    $id = if (Test-Path $SegmentsFile) { Get-SegmentId (Get-Content $SegmentsFile) $EdgeNet } else { '' }
    if (-not $id) { return "The lab network '$EdgeNet' does not exist yet. Create the lab first: .\lab.ps1 up" }
    $vmx = if (Test-Path -LiteralPath $Vm -PathType Leaf) { (Resolve-Path -LiteralPath $Vm).Path }
           else { @(Get-KaliCandidates $Prefix | Where-Object { $_.Name -eq $Vm } | ForEach-Object { $_.Path }) | Select-Object -First 1 }
    if (-not $vmx -or $vmx -notlike '*.vmx' -or -not (Test-Path -LiteralPath $vmx)) {
        return "No VM called '$Vm'. Run .\lab.ps1 kali to list them, or give the path of its .vmx file."
    }
    # Workstation keeps the settings of open VMs in memory and would write the old ones back.
    if (Get-Process -Name vmware -ErrorAction SilentlyContinue) {
        return 'Close the VMware Workstation window first (the lab keeps running), then run this again.'
    }
    $vmware = Get-VmwareInstall
    if ($vmware -and (& $vmware.Vmrun -T ws list | Where-Object { $_ -eq $vmx })) { return "Shut down '$Vm' first (it is running)." }
    $lines = Read-VmwareText $vmx
    if (Get-VmxValue $lines 'checkpoint.vmState') { return "'$Vm' is suspended: resume it, shut it down and run this again." }
    if (-not (Test-Path -LiteralPath "$vmx.before-lab")) { Copy-Item -LiteralPath $vmx "$vmx.before-lab" }
    Write-VmwareText $vmx (Set-VmxSegment $lines $id)

    $prefs = Join-Path $env:APPDATA 'VMware\preferences.ini'
    if (Test-Path $prefs) { Write-VmwareText $prefs (Set-NamedSegment (Read-VmwareText $prefs) $EdgeNet $id) }
    ''
}

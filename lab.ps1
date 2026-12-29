<#
=============================================================================
 Tenant 0 - one entry point for everything, on Windows (PowerShell).
 Only a hypervisor (VirtualBox or VMware Workstation Pro) and Vagrant are needed on this
 PC: Ansible runs inside the lab.

     INSTALL.cmd                 double-click it: VirtualBox + Vagrant, and builds the lab
     INSTALL-VMWARE.cmd          the same, on VMware Workstation Pro
     .\lab.ps1 install [vmware]  the same, from PowerShell
     .\lab.ps1                   show every command

 If scripts are blocked, use .\lab.cmd instead of .\lab.ps1 (same commands).
=============================================================================
#>
param([Parameter(Position = 0)][string]$Command = 'help',
      [Parameter(Position = 1)][string]$Arg = '')
$ErrorActionPreference = 'Continue'
$Root = $PSScriptRoot
Set-Location $Root
if (-not $env:PROFILE) { $env:PROFILE = 'lite' }
# The bigger profile is asked for as 'extended'; inside the lab it is 'ampliado'.
if ($env:PROFILE -eq 'extended') { $env:PROFILE = 'ampliado' }
$Prefix = if ($env:PTL_PREFIX) { $env:PTL_PREFIX } else { 'PTL' }
$EdgeNet = "$($Prefix.ToLower())_edge"
$VBoxManage = 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe'
. (Join-Path $Root 'tools\ptl-vmware.ps1')
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

function Banner($t) { Write-Host ""; Write-Host "== $t ==" -ForegroundColor Cyan }
function Step($t)   { Write-Host ""; Write-Host "> $t" -ForegroundColor Cyan }
function Ok($t)     { Write-Host "  [OK] $t" -ForegroundColor Green }
function Warn($t)   { Write-Host "  [!]  $t" -ForegroundColor Yellow }
function Bad($t)    { Write-Host "  [X]  $t" -ForegroundColor Red }
function Info($t)   { Write-Host "       $t" }
function Hint($t)   { Write-Host "         -> $t" -ForegroundColor DarkGray }
function Fail($t)   { Write-Host ""; Bad $t; exit 1 }

function Update-SessionPath {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
}
function Test-Vagrant { Update-SessionPath; [bool](Get-Command vagrant -ErrorAction SilentlyContinue) }
function Test-HyperV { [bool](Get-CimInstance Win32_ComputerSystem).HypervisorPresent }

# --- hypervisor: VirtualBox (default) or VMware Workstation -----------------------------
# Same order as the Vagrantfile: PTL_PROVIDER, the VMs that already exist in this folder,
# the choice saved by `setup|install|up vmware`, VirtualBox.
$ProviderFile = Join-Path $Root '.vagrant\ptl\provider'
function Get-ProviderName($p) { if ($p -eq 'vmware_desktop') { 'VMware Workstation' } else { 'VirtualBox' } }
function ConvertTo-Provider($name) {
    switch ("$name".Trim().ToLower()) {
        { $_ -in 'virtualbox', 'vbox' } { return 'virtualbox' }
        { $_ -in 'vmware', 'vmware_desktop', 'vmware_workstation' } { return 'vmware_desktop' }
        default { return '' }
    }
}
function Get-ProviderInUse {
    foreach ($p in 'virtualbox', 'vmware_desktop') {
        if (Test-Path (Join-Path $Root ".vagrant\machines\*\$p\id")) { return $p }
    }
    ''
}
function Get-LabProvider {
    if ($env:PTL_PROVIDER) {
        $p = ConvertTo-Provider $env:PTL_PROVIDER
        if (-not $p) { Fail "PTL_PROVIDER=$env:PTL_PROVIDER is not valid: use virtualbox or vmware." }
        return $p
    }
    $p = Get-ProviderInUse
    if (-not $p -and (Test-Path $ProviderFile)) { $p = ConvertTo-Provider (Get-Content $ProviderFile -TotalCount 1) }
    if ($p) { $p } else { 'virtualbox' }
}
# `lab setup|install|up <hypervisor>`: remember the choice for every later command.
function Select-Provider($name) {
    if ($name) {
        $p = ConvertTo-Provider $name
        if (-not $p) { Fail "Unknown hypervisor '$name': use virtualbox or vmware." }
        $env:PTL_PROVIDER = $p
    }
    $script:Provider = Get-LabProvider
    $used = Get-ProviderInUse
    if ($used -and $used -ne $script:Provider) {
        Fail "This folder already holds a lab made with $(Get-ProviderName $used). Delete it first (.\lab.ps1 destroy) or use another copy of the folder."
    }
    if ($name) {
        New-Item -ItemType Directory -Force (Split-Path $ProviderFile) | Out-Null
        Set-Content -Path $ProviderFile -Value $script:Provider -Encoding ASCII
    }
    $script:Vmware = $script:Provider -eq 'vmware_desktop'
}

# --- has the lab been configured? -------------------------------------------------------
# Vagrant marks a VM as provisioned before its first configuration ends, so after a run
# that stopped half way a plain `vagrant up` skips that VM. Until a configuration has
# finished (for this profile), `up` configures again the VMs that already exist.
$ConfiguredFile = Join-Path $Root '.vagrant\ptl\configured'
function Test-Configured {
    (Test-Path $ConfiguredFile) -and ("$(Get-Content $ConfiguredFile -TotalCount 1)".Trim() -eq $env:PROFILE)
}
function Set-Configured {
    New-Item -ItemType Directory -Force (Split-Path $ConfiguredFile) | Out-Null
    Set-Content -Path $ConfiguredFile -Value $env:PROFILE -Encoding ASCII
}
function Get-UpCommand { if (Test-Configured) { 'vagrant up' } else { 'vagrant up --provision' } }

# Machines that exist (so start/snapshot never create a VM the user skipped or removed)
function Get-CreatedMachines {
    vagrant status --machine-readable | ForEach-Object {
        $f = $_ -split ','
        if ($f.Count -ge 4 -and $f[2] -eq 'state' -and $f[3] -ne 'not_created') { $f[1] }
    }
}

function Show-Usage {
    Write-Host @"

Tenant 0 - vulnerable web + Active Directory pentesting lab

  Easiest: double-click INSTALL.cmd  (or: .\lab.ps1 install) - does all of "First time"
  On VMware Workstation Pro instead of VirtualBox: INSTALL-VMWARE.cmd  (or: .\lab.ps1 install vmware)

  First time
    .\lab.ps1 setup          install VirtualBox + Vagrant (only once); for VMware: setup vmware
    .\lab.ps1 check          check this PC is ready (changes nothing)
    .\lab.ps1 up             create and configure the lab (1-3 h the first time)
    .\lab.ps1 verify         check every layer works
    .\lab.ps1 info           URLs, how to connect your Kali, credentials

  Playing
    .\lab.ps1 kali "<VM>"    plug your Kali VM into the lab network
    .\lab.ps1 snapshot       save the current state as 'clean'
    .\lab.ps1 reset          go back to the 'clean' snapshot
    .\lab.ps1 stop | start   power the lab off / on (keeps everything)
    .\lab.ps1 status         what is running
    .\lab.ps1 watch          restart a Windows VM that hangs (VirtualBox on Hyper-V; runs on its own during up)

  Advanced
    .\lab.ps1 provision      re-run the configuration (safe to repeat)
    .\lab.ps1 diagnose <log> explain a failed run from its log
    .\lab.ps1 destroy        delete the lab VMs (asks first)

  Bigger lab:  `$env:PROFILE='extended'; .\lab.ps1 up   (needs ~38 GB RAM)
"@
}

# --- check -------------------------------------------------------------------------
# VMware part of the check: prints it and returns how many problems it found.
function Test-VmwareTools {
    $bad = 0
    $vmw = Get-VmwareInstall
    if (-not $vmw) { Bad "VMware Workstation Pro is not installed"; Hint ".\lab.ps1 setup vmware"; return 1 }
    if (Test-VmwareVersion $vmw.Version) { Ok "VMware Workstation $($vmw.Version)" }
    else { Bad "VMware Workstation $($vmw.Version) is too old (need 17.5 or newer)"; Hint $VmwareDownloadPage; $bad++ }
    $svc = Get-VmwareUtilityService
    if (-not $svc) { Bad "The Vagrant VMware Utility is not installed"; Hint ".\lab.ps1 setup vmware"; $bad++ }
    elseif ($svc.Status -ne 'Running') { Bad "The Vagrant VMware Utility service is stopped"; Hint "As administrator: Start-Service $($svc.Name)"; $bad++ }
    elseif (-not (Test-VmwareVisible $vmw)) { Bad "Vagrant does not see this VMware Workstation yet (VMware was installed or updated)"; Hint ".\lab.ps1 setup vmware"; $bad++ }
    else { Ok "Vagrant VMware Utility (service running)" }
    foreach ($s in 'VMware NAT Service', 'VMnetDHCP') {
        $x = Get-Service -Name $s -ErrorAction SilentlyContinue
        if (-not $x -or $x.Status -ne 'Running') {
            Bad "The '$s' service is not running: the VMs would get no network"
            Hint "As administrator: Start-Service '$s'   (missing? VMware > Edit > Virtual Network Editor > Restore Defaults)"; $bad++
        }
    }
    return $bad
}

function Invoke-Check {
    $fails = 0; $warns = 0
    Banner "Tenant 0 preflight (profile: $env:PROFILE, on $(Get-ProviderName $Provider))"
    $needRam = if ($env:PROFILE -eq 'ampliado') { 38 } else { 22 }
    # Linked clones: each VM only stores its differences from the box (~25 GB for lite).
    $needDisk = if ($env:PROFILE -eq 'ampliado') { 110 } else { 80 }   # measured: VM base images ~33 + VMs ~35 (+~8 FS01) + snapshots
    $vhome = if ($env:VAGRANT_HOME) { $env:VAGRANT_HOME } else { Join-Path $env:USERPROFILE '.vagrant.d' }
    $box = Join-Path $vhome 'boxes\gusztavvargadr-VAGRANTSLASH-windows-server\*'   # <version>\[amd64\]<provider>
    if (-not (Test-Path "$box\$Provider") -and -not (Test-Path "$box\*\$Provider")) { $needDisk += 25 }   # boxes still to download

    Step "Hardware"
    if ($env:PROCESSOR_ARCHITECTURE -eq 'AMD64') { Ok "x86-64 CPU" } else { Bad "CPU is $env:PROCESSOR_ARCHITECTURE: the lab needs x86-64"; $fails++ }
    $ram = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
    if ($ram -ge $needRam) { Ok "RAM: $ram GB (need $needRam)" }
    elseif ($ram -ge $needRam - 3) { Warn "RAM: $ram GB - tight (recommended $needRam). Close other programs while the lab runs."; $warns++ }
    else { Bad "RAM: $ram GB - not enough (need $needRam)"; $fails++ }
    $drive = (Get-Item $Root).PSDrive
    $free = [math]::Round($drive.Free / 1GB)
    if (Test-Path (Join-Path $Root ".vagrant\machines\gw01\$Provider\id")) { $needDisk = 10 }
    if ($free -ge $needDisk) { Ok "Free disk on $($drive.Name): $free GB (need $needDisk)" }
    else { Bad "Free disk on $($drive.Name): $free GB - need $needDisk"; Hint "The lab needs ~80 GB (+25 GB the first time, for the downloads). Free up space, then run this again"; $fails++ }
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    if ((Test-HyperV) -or $cpu.VirtualizationFirmwareEnabled) { Ok "Hardware virtualization enabled" }
    else { Bad "Hardware virtualization is OFF"; Hint "Enable Intel VT-x / AMD-V (SVM) in the BIOS/UEFI"; $fails++ }
    if (Test-HyperV) {
        Warn "Hyper-V is active (WSL2, Docker Desktop, VBS...): $(Get-ProviderName $Provider) runs slower. The lab adapts itself (1 vCPU per VM, longer timeouts)."
        Hint "Optional, for full speed: turn Hyper-V off - but WSL2/Docker Desktop stop working until you turn it back on"
        $warns++
    }

    Step "Tools"
    if ($Vmware) { $fails += Test-VmwareTools }
    elseif (Test-Path $VBoxManage) {
        $v = ((& $VBoxManage --version) -replace 'r.*', '')
        if ([version]$v -ge [version]'7.0') { Ok "VirtualBox $v" } else { Bad "VirtualBox $v is too old (need 7.x)"; Hint ".\lab.ps1 setup"; $fails++ }
        $inacc = & $VBoxManage list vms | Select-String 'inaccessible'
        if ($inacc) {
            Bad "VirtualBox has broken (<inaccessible>) VMs - Vagrant crashes on them:"
            $inacc | ForEach-Object { Info $_.Line }
            Hint ".\lab.ps1 setup offers to remove them (their files are kept)"; $fails++
        } else { Ok "No broken VMs registered in VirtualBox" }
        $mine = & $VBoxManage list vms | Select-String "`"$Prefix-"
        if ($mine -and -not (Test-Path (Join-Path $Root '.vagrant\machines'))) {
            Warn "VirtualBox already has $Prefix-* VMs that this folder did not create (another copy of the lab?)"
            Hint "Go to that copy and run '.\lab.ps1 destroy', or use another prefix: `$env:PTL_PREFIX='PTL2'"; $warns++
        }
        foreach ($m in $mine) {
            $name = ($m.Line -split '"')[1]
            if ((& $VBoxManage showvminfo $name --machinereadable) -match '^VMState="paused"') {
                Bad "$name is PAUSED (VirtualBox pauses VMs when the disk fills up)"
                Hint "Free disk space, then resume it from VirtualBox (Machine > Pause) and run the same command again"; $fails++
            }
        }
    } else { Bad "VirtualBox is not installed"; Hint ".\lab.ps1 setup"; $fails++ }
    if (Test-Vagrant) {
        $vv = ((vagrant --version) -replace 'Vagrant ', '').Trim()
        if ([version]$vv -ge [version]'2.4.0') { Ok "Vagrant $vv" } else { Bad "Vagrant $vv is too old (need 2.4+)"; Hint ".\lab.ps1 setup"; $fails++ }
        if ($Vmware) {
            if (Test-VmwarePlugin) { Ok "Vagrant plugin for VMware" }
            else { Bad "The Vagrant plugin for VMware is not installed"; Hint ".\lab.ps1 setup vmware"; $fails++ }
        }
    } else { Bad "Vagrant is not installed (or a new terminal is needed after installing it)"; Hint ".\lab.ps1 setup"; $fails++ }

    Step "Lab"
    if ((Test-Path (Join-Path $Root 'Vagrantfile')) -and (Test-Path (Join-Path $Root 'ansible\deploy\site.yml'))) { Ok "Lab folder: $Root" } else { Bad "This doesn't look like the lab folder"; $fails++ }
    try { $null = Invoke-WebRequest -UseBasicParsing -Uri 'https://registry.vagrant.gusztavvargadr.me/api/v2/vagrant/gusztavvargadr/windows-server' -TimeoutSec 10; Ok "Internet access (VM images server)" }
    catch { Warn "Can't reach registry.vagrant.gusztavvargadr.me - the first 'up' downloads the VM images from there (~25 GB)"; $warns++ }

    Write-Host ""
    if ($fails -gt 0) { Bad "$fails problem(s) to fix first (see the -> lines). Then run this again."; return $false }
    if ($warns -gt 0) { Warn "Ready, with $warns warning(s)." } else { Ok "All good: this PC is ready for Tenant 0." }
    return $true
}

# --- diagnose -------------------------------------------------------------------------
# -Failed: the run that wrote the log stopped (so "no errors found" would not be true).
function Invoke-Diagnose($log, [switch]$Failed) {
    Step "What went wrong"
    $text = Get-Content $log -Raw -ErrorAction SilentlyContinue
    $rows = @(Get-Content (Join-Path $Root 'tools\diagnose.tsv') | Where-Object { $_ -and -not $_.StartsWith('#') } | ForEach-Object { , ($_ -split "`t") })
    $found = 0
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $r = $rows[$i]
        if ($i -eq $rows.Count - 1 -and $found -gt 0) { break }   # last row = generic fallback
        if ($text -cmatch $r[0]) {    # -cmatch: the case counts, as in lab.sh (grep -E)
            $found++; Bad $r[1]
            # ("lab up" in the list becomes ".\lab.ps1 up" here; the word "lab" elsewhere stays)
            $r[2] -split '\|' | ForEach-Object { Hint ($_ -replace '(?<![\w./\\-])lab (?=(setup|install|check|up|provision|verify|info|kali|snapshot|reset|stop|start|status|diagnose|destroy)\b)', '.\lab.ps1 ') }
        }
    }
    if ($found -eq 0) {
        $lines = @(Select-String -CaseSensitive -Path $log -Pattern 'fatal:|UNREACHABLE|^There was an error|^An error|Error' | Select-Object -First 5)
        if ($lines) {
            Bad "Unknown error. The first failing lines were:"
            $lines | ForEach-Object { Info $_.Line }
        }
        elseif (-not $Failed) { Ok "No errors found in this log."; return }
        else {
            Bad "The run stopped, and this is not one of the failures the lab knows. Its last lines:"
            @(Get-Content $log | Where-Object { "$_".Trim() }) | Select-Object -Last 12 | ForEach-Object { Info $_ }
        }
    }
    Write-Host ""
    Info "Full log: $log"
    Info "Nothing is lost: fix the cause and run the same command again - finished steps are skipped."
}

function Invoke-Logged($name, $cmdline) {
    New-Item -ItemType Directory -Force (Join-Path $Root 'logs') | Out-Null
    $script:Log = Join-Path $Root ("logs\{0}-{1}.log" -f $name, (Get-Date -Format 'yyyyMMdd-HHmmss'))
    & cmd.exe /c "$cmdline 2>&1" | Tee-Object -FilePath $script:Log | Out-Host   # Out-Host: show it live, keep it out of the return value
    $rc = $LASTEXITCODE
    $bad = Select-String -Path $script:Log -Pattern '(unreachable|failed)=[1-9]' -Quiet
    return ($rc -eq 0 -and -not $bad)
}

# --- freeze watchdog ------------------------------------------------------------------
# With Hyper-V active, a Windows VM can hang from the inside while VirtualBox still says
# "running" (see tools\ptl-watchdog.ps1). While vagrant up / provision run, a hidden
# process resets any VM that is frozen. PTL_WATCHDOG=0 turns it off.
$script:WdLog = ''
$script:WdStop = ''
function Start-Watchdog {
    if ($env:PTL_WATCHDOG -eq '0' -or $Vmware) { return $null }   # that hang is VirtualBox's, not VMware's
    try {
        $wd = Join-Path $Root 'tools\ptl-watchdog.ps1'
        if (-not (Test-Path $wd)) { return $null }
        New-Item -ItemType Directory -Force (Join-Path $Root 'logs') | Out-Null
        $script:WdStop = Join-Path ([IO.Path]::GetTempPath()) ("ptl-wd-stop-{0}" -f $PID)
        Remove-Item $script:WdStop -Force -ErrorAction SilentlyContinue
        $script:WdLog = Join-Path $Root ("logs\watchdog-{0}.log" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
        $argl = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$wd`"", '-Prefix', $Prefix,
                  '-ParentPid', $PID, '-StopFile', "`"$script:WdStop`"", '-LogFile', "`"$script:WdLog`"")
        $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $argl -WindowStyle Hidden -PassThru
        Info "Freeze watchdog is on: it restarts a Windows VM that hangs (log: $script:WdLog)"
        return $p
    }
    catch { Warn "Could not start the freeze watchdog: $($_.Exception.Message)"; return $null }
}
function Stop-Watchdog($p) {
    if (-not $p) { return }
    try {
        New-Item -ItemType File -Force $script:WdStop | Out-Null
        if (-not $p.WaitForExit(20000)) { $p.Kill() }
    } catch { }
    Remove-Item $script:WdStop -Force -ErrorAction SilentlyContinue
}
function Get-WatchdogResets {
    if ($script:WdLog -and (Test-Path $script:WdLog)) { return @(Select-String -Path $script:WdLog -Pattern ': FROZEN, RESET').Count }
    return 0
}
# What a temporary failure looks like in a log: a VM that did not answer, a timeout, a
# network blip. A task that really failed ("FAILED!") is not on this list: repeating it
# would only cost time.
$TransientRe = 'UNREACHABLE|[Tt]imed out|WinRMOperationTimeoutError|Connection (reset|aborted|refused)|SSH connection was reset|BrokenPipe|Max retries exceeded|No route to host|Temporary failure in name resolution|Could not resolve host|error occurred while downloading|Service Unavailable|PyPI did not deliver|available VMware adapters in use'
# The case counts: every Ansible summary has "unreachable=0", which is not "UNREACHABLE!".
function Test-TransientLog($log) { [bool](Select-String -CaseSensitive -Path $log -Pattern $TransientRe -Quiet) }

# Run a logged command with the watchdog on, and repeat it (at most twice) when it stopped
# on something temporary: the watchdog had to restart a frozen VM, or the log shows an
# unreachable VM / a timeout / a network blip. Finished steps are skipped, so each repeat
# carries on where the run stopped. A failure that is not of that kind is not repeated.
function Invoke-WithWatchdog($name, $cmdline) {
    $wd = Start-Watchdog
    try {
        $ok = Invoke-Logged $name $cmdline
        $handled = 0
        $retries = 0
        while (-not $ok -and $retries -lt 2) {
            $resets = Get-WatchdogResets
            $transient = Test-TransientLog $script:Log
            if (-not ($resets -gt $handled -or $transient)) { break }
            $handled = $resets
            $retries++
            if ($resets -gt 0) { Warn "A Windows VM froze and was restarted during that run." }
            else { Warn "That run stopped on something usually temporary (a VM that did not answer, a timeout or a network blip)." }
            Info "Trying again (attempt $($retries + 1) of 3): finished steps are skipped."
            Start-Sleep -Seconds $(if ($env:PTL_RETRY_PAUSE) { [int]$env:PTL_RETRY_PAUSE } else { 30 })
            $ok = Invoke-Logged "$name-retry$retries" $cmdline
        }
        return $ok
    }
    finally { Stop-Watchdog $wd }
}

# On VMware no port is forwarded: this PC opens the scoreboard at GW01's own address.
function Get-ScoreboardUrl {
    if (-not $Vmware) { return 'http://127.0.0.1:8090/' }
    $ip = if (Get-Command vagrant -ErrorAction SilentlyContinue) {
        vagrant ssh-config gw01 2>$null | ForEach-Object { if ($_ -match '^\s*HostName\s+(\S+)') { $Matches[1] } } | Select-Object -First 1
    }
    if ($ip) { "http://${ip}:8090/" } else { "(start the lab and run .\lab.ps1 info again)" }
}

function Show-Info {
    $byHand = if ($Vmware) { "VMware > Kali > Settings > Network Adapter > LAN segment: $EdgeNet" }
              else { "VirtualBox > Kali > Settings > Network > Internal Network, name: $EdgeNet" }
    Write-Host @"

  How to play
    1. Plug your Kali into the lab (Kali powered off):  .\lab.ps1 kali "<name of your Kali VM>"
       (or by hand: $byHand)
    2. Inside Kali, give it this IP:
         sudo nmcli con add type ethernet ifname eth0 con-name ptl ipv4.method manual ipv4.addresses 10.50.0.100/24 ipv4.gateway 10.50.0.1
         sudo nmcli con up ptl
    3. From Kali:
         Target website   http://10.50.0.1/
         Scoreboard       http://10.50.0.1:8090/     (13 objectives, 17 in extended - paste flags here)

  Organizers only
         Scoreboard from this PC: $(Get-ScoreboardUrl)
         This deployment's flags: soluciones\flags.txt  - never give it to players.
"@
}

# --- commands -------------------------------------------------------------------------
# Build the lab: check, vagrant up, explain. Returns $true when the lab is up.
function Invoke-Up {
    if (-not (Invoke-Check)) { Bad "Fix the problems above (see the -> lines), then run the same command again."; return $false }
    Banner "Bringing up Tenant 0 ($env:PROFILE, on $(Get-ProviderName $Provider))"
    Info "First time: it downloads ~25 GB (the VM images first, before any VM starts) and configures every VM. Expect 1-3 hours."
    Info "You can leave it running, with this window open. Everything is also saved in logs\."
    Info "(The warnings about IPs ending in .1 are expected: GW01 is the lab's router.)"
    if (-not (Test-Configured) -and (Get-ProviderInUse)) {
        Info "An earlier run did not finish: this one carries on, and configures again the VMs that exist."
    }
    if (Invoke-WithWatchdog 'up' (Get-UpCommand)) {
        Set-Configured
        Banner "Tenant 0 is up"
        Show-Info
        return $true
    }
    Invoke-Diagnose $script:Log -Failed
    return $false
}

# Installs what is missing. The Vagrant plugin is per user, so it goes here and not in the
# setup script, which may run as another (administrator) account.
function Invoke-Setup([switch]$NoPause) {
    $opts = @('-Provider', $Provider)
    if ($NoPause) { $opts += '-NoPause' }
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'tools\setup-windows.ps1') @opts | Out-Host
    if ($LASTEXITCODE -ne 0) { return $false }
    if (-not (Test-Vagrant) -and (Test-Path 'C:\Program Files\Vagrant\bin\vagrant.exe')) { $env:Path += ';C:\Program Files\Vagrant\bin' }
    if ($Vmware -and (Get-Command vagrant -ErrorAction SilentlyContinue) -and -not (Test-VmwarePlugin)) {
        Step "Vagrant plugin for VMware"
        vagrant plugin install vagrant-vmware-desktop | Out-Host
        if (-not (Test-VmwarePlugin)) { Bad "The plugin did not install. Try: vagrant plugin install vagrant-vmware-desktop"; return $false }
        Ok "vagrant-vmware-desktop installed"
    }
    return $true
}

# VMware was updated after the setup and Vagrant lost sight of it: fix it instead of failing.
function Restore-VmwareSupport {
    $vmw = Get-VmwareInstall
    if (-not $vmw -or -not (Get-VmwareUtilityService) -or (Test-VmwareVisible $vmw)) { return }
    Info "VMware Workstation changed since the setup: running the setup again so that Vagrant sees it."
    if (-not (Invoke-Setup -NoPause)) { Fail "The setup did not finish (see above). Fix it and run the same command again." }
}

if ($env:PTL_LAB_PS_LIB -eq '1') { return }   # the tests load the functions above and stop here

$choice = if ($Command -in 'setup', 'install', 'up') { $Arg } else { '' }
if ($Command -notin 'help', '-h', '--help', '/?', 'diagnose') { Select-Provider $choice }
if ($Vmware -and $Command -in 'up', 'start', 'stop', 'provision', 'verify', 'snapshot', 'reset', 'destroy') { Restore-VmwareSupport }

switch ($Command.ToLower()) {
    'setup' { if (Invoke-Setup) { exit 0 } else { exit 1 } }
    'install' {
        Banner "Tenant 0 - full install (one step)"
        $what, $installer = if ($Vmware) { "Vagrant and its VMware support", 'INSTALL-VMWARE.cmd' } else { 'VirtualBox + Vagrant', 'INSTALL.cmd' }
        Info "1) installs $what if missing   2) builds the lab   3) checks it   4) shows how to play"
        Info "Only step 1 may ask for administrator rights. The rest runs on its own (1-3 hours the first time)."
        if (-not (Invoke-Setup -NoPause)) { Fail "The setup did not finish (see above). Fix it and run $installer again." }
        if (-not (Get-Command vagrant -ErrorAction SilentlyContinue)) { Fail "Vagrant is installed but Windows does not see it yet: restart Windows, then run $installer again." }
        if (-not (Invoke-Up)) { exit 1 }
        Banner "Checking every layer"
        & cmd.exe /c "vagrant ssh gw01 -c ""bash /vagrant/tools/verify-lab.sh"""
        Write-Host ""
        Info "Next (recommended):  .\lab.cmd snapshot  save this clean state, to go back with .\lab.cmd reset"
    }
    'check' { if (Invoke-Check) { exit 0 } else { exit 1 } }
    'up' {
        if (-not (Invoke-Up)) { exit 1 }
        Write-Host ""
        Info "Recommended now:"
        Info "  .\lab.ps1 verify      confirm every layer"
        Info "  .\lab.ps1 snapshot    save this clean state for quick resets"
    }
    'provision' {
        Banner "Re-running the lab configuration"
        if (Invoke-WithWatchdog 'provision' 'vagrant provision --provision-with lab-ip,controller,lab') { Set-Configured; Ok "Configuration finished without errors" }
        else { Invoke-Diagnose $script:Log -Failed; exit 1 }
    }
    'watch' {
        if ($Vmware) { Info "Not needed on VMware: the hang it watches for only happens to VirtualBox on Hyper-V."; exit 0 }
        Banner "Freeze watchdog (Ctrl+C to stop)"
        Info "Restarts a Windows VM that hangs (no WinRM and a still screen for 10 min). It does nothing else."
        & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'tools\ptl-watchdog.ps1') -Prefix $Prefix
    }
    'verify' { & cmd.exe /c "vagrant ssh gw01 -c ""bash /vagrant/tools/verify-lab.sh"""; exit $LASTEXITCODE }
    'info' { Show-Info }
    'kali' {
        if ($Vmware) {
            if (-not $Arg) {
                Info "Your VMware VMs:"; Get-KaliCandidates $Prefix | ForEach-Object { Info "  `"$($_.Name)`"   $($_.Path)" }
                Fail "Usage: .\lab.ps1 kali ""<VM name, or the path of its .vmx file>"""
            }
            $why = Connect-VmwareKali -Vm $Arg -EdgeNet $EdgeNet -SegmentsFile (Join-Path $Root '.vagrant\ptl\vmware-segments.txt') -Prefix $Prefix
            if ($why) { Fail $why }
            Ok "'$Arg' network adapter 1 -> LAN segment '$EdgeNet'"
            Info "Open VMware, start it and set its IP (.\lab.ps1 info, step 2)."
            break
        }
        if (-not $Arg) {
            Info "Your VirtualBox VMs:"; & $VBoxManage list vms | Where-Object { $_ -notmatch "`"$Prefix-" } | ForEach-Object { Info "  $_" }
            Fail "Usage: .\lab.ps1 kali ""<VM name>"""
        }
        $state = (& $VBoxManage showvminfo $Arg --machinereadable 2>$null | Select-String '^VMState=') -replace 'VMState="|"', ''
        if (-not $state) { Fail "No VM called '$Arg'. Run .\lab.ps1 kali to list them." }
        if ($state -notin 'poweroff', 'saved', 'aborted') { Fail "Power off '$Arg' first (it is $state)." }
        & $VBoxManage modifyvm $Arg --nic1 intnet --intnet1 $EdgeNet
        if ($LASTEXITCODE -eq 0) { Ok "'$Arg' adapter 1 -> Internal Network '$EdgeNet'"; Info "Start it and set its IP (.\lab.ps1 info, step 2)." }
        else { Fail "Could not change '$Arg'." }
    }
    'snapshot' {
        Banner "Saving snapshot 'clean' (stops the lab for a moment)"
        $vms = @(Get-CreatedMachines)
        if (-not $vms) { Fail "There is no lab yet. Create it with: .\lab.ps1 up" }   # (with no names, `vagrant up` would create one)
        vagrant halt
        vagrant snapshot save -f clean
        $rc = $LASTEXITCODE
        Info "Starting the lab again..."
        vagrant up --no-provision @vms | Out-Null
        $up = $LASTEXITCODE
        if ($rc -ne 0) { Fail "The snapshot failed (see above)." }
        if ($up -ne 0) { Fail "The snapshot is saved, but the lab did not start again. Start it with: .\lab.ps1 start" }
        Ok "Saved. Go back to it anytime with: .\lab.ps1 reset"
    }
    'reset' {
        Banner "Restoring snapshot 'clean'"
        $bad = @()
        $vms = @(Get-CreatedMachines)
        if (-not $vms) { Fail "There is no lab yet. Create it with: .\lab.ps1 up" }
        foreach ($vm in $vms) {
            vagrant snapshot restore --no-provision $vm clean
            if ($LASTEXITCODE -ne 0) { $bad += $vm }
        }
        if ($bad) { Bad "Not restored: $($bad -join ', ') (no 'clean' snapshot? Save one with: .\lab.ps1 snapshot)"; exit 1 }
        Ok "Lab back to its clean state"
    }
    'stop' { vagrant halt }
    'start' { $vms = @(Get-CreatedMachines); if (-not $vms) { Fail "There is no lab yet. Create it with: .\lab.ps1 up" }; vagrant up --no-provision @vms }
    'status' { vagrant status }
    'diagnose' {
        if (-not $Arg -or -not (Test-Path $Arg)) { Fail "Usage: .\lab.ps1 diagnose <log file>   (logs are in the logs\ folder)" }
        Invoke-Diagnose (Resolve-Path $Arg).Path
    }
    'destroy' {
        Warn "This deletes the lab VMs (the downloaded boxes are kept)."
        $a = Read-Host "       Type 'delete' to confirm"
        if ($a -ne 'delete') { Fail "Cancelled." }
        vagrant destroy -f
        # The flags are saved per lab (.vagrant\ptl\flags.json) so re-applying one play never
        # desyncs the scoreboard; a destroyed lab must not hand its flags to the next one.
        if ($LASTEXITCODE -eq 0) { Remove-Item -LiteralPath (Join-Path $PSScriptRoot '.vagrant\ptl\flags.json'), $ConfiguredFile -Force -ErrorAction SilentlyContinue }
        if ($LASTEXITCODE -eq 0) { Ok "Lab deleted. '.\lab.ps1 up' builds a fresh one (with new flags)." }
    }
    { $_ -in 'help', '-h', '--help', '/?' } { Show-Usage }
    default { Show-Usage; Fail "Unknown command: $Command" }
}

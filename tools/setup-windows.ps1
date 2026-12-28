<#
=============================================================================
 Tenant 0 - Windows setup. Installs the only two things the lab needs on this
 PC: a hypervisor and Vagrant. (Ansible runs inside the lab: no WSL needed.)

 Normally launched with:   .\lab.ps1 setup            VirtualBox (default)
                           .\lab.ps1 setup vmware     VMware Workstation Pro
 VMware Workstation itself has to be installed by hand (its download asks for a free
 Broadcom account); this script installs what Vagrant needs to drive it.
 Safe to run again: it skips what is already installed.
     -CheckOnly   only check, change nothing
     -NoPause     don't wait for Enter at the end (used by INSTALL.cmd)
=============================================================================
#>
param([switch]$CheckOnly, [switch]$NoPause,
      [ValidateSet('virtualbox', 'vmware_desktop')][string]$Provider = 'virtualbox')
$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $PSScriptRoot
$VBoxManage = 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe'
$Vmware = $Provider -eq 'vmware_desktop'
. (Join-Path $PSScriptRoot 'ptl-vmware.ps1')

function Banner($t) { Write-Host ""; Write-Host "== $t ==" -ForegroundColor Cyan }
function Step($t)   { Write-Host ""; Write-Host "> $t" -ForegroundColor Cyan }
function Ok($t)     { Write-Host "  [OK] $t" -ForegroundColor Green }
function Warn($t)   { Write-Host "  [!]  $t" -ForegroundColor Yellow }
function Bad($t)    { Write-Host "  [X]  $t" -ForegroundColor Red }
function Info($t)   { Write-Host "       $t" }
function Stop-Setup($t) { Bad $t; Write-Host ""; Read-Host "Press Enter to close"; exit 1 }
function Update-SessionPath {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
}

# --- Elevate only if something has to be installed ----------------------------------
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
Update-SessionPath
$vmw = if ($Vmware) { Get-VmwareInstall }
$haveHypervisor = if ($Vmware) { [bool](Get-VmwareUtilityService) -and (Test-VmwareVisible $vmw) }
                  else { (Test-Path $VBoxManage) -and ([version]((& $VBoxManage --version) -replace 'r.*', '') -ge [version]'7.0') }
$vgCmd = Get-Command vagrant -ErrorAction SilentlyContinue
$haveVagrant = $vgCmd -and ([version](((vagrant --version) -replace 'Vagrant ', '').Trim()) -ge [version]'2.4.0')
if ($Vmware) {   # before asking for administrator rights: without Workstation there is nothing to do
    $why = if (-not $vmw) { 'VMware Workstation Pro is not installed.' }
           elseif (-not (Test-VmwareVersion $vmw.Version)) { "VMware Workstation $($vmw.Version) is too old (need 17.5 or newer)." }
    if ($why) {
        Write-Host ""
        Bad $why
        Info "Install VMware Workstation Pro (any version from 17.5 on) and run this again. It is free,"
        Info "but the download needs a Broadcom account:  $VmwareDownloadPage"
        exit 1
    }
}
if (-not $isAdmin -and -not $CheckOnly -and -not ($haveHypervisor -and $haveVagrant)) {
    Write-Host ""
    Write-Host "$(if ($Vmware) { "Vagrant and its VMware utility" } else { 'VirtualBox/Vagrant' }) must be installed: Windows will ask for administrator rights (click Yes)." -ForegroundColor Cyan
    Write-Host "The install runs in a second window; this one continues when it finishes."
    $argList = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -NoPause -Provider $Provider"
    try { $p = Start-Process powershell -Verb RunAs -ArgumentList $argList -Wait -PassThru }
    catch { Write-Host "  [X]  Administrator rights were refused. Run this again and click Yes." -ForegroundColor Red; exit 1 }
    exit $p.ExitCode
}

Banner "Tenant 0 - Windows setup"
Info "Lab folder: $Root"

# --- 1. This PC ----------------------------------------------------------------------
Step "1/4 Checking this PC"
if ($env:PROCESSOR_ARCHITECTURE -ne 'AMD64') { Stop-Setup "This lab needs an x86-64 (Intel/AMD) PC. Found: $env:PROCESSOR_ARCHITECTURE" }
Ok "x86-64 CPU"
$ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
if ($ramGB -ge 22) { Ok "RAM: $ramGB GB" }
elseif ($ramGB -ge 19) { Warn "RAM: $ramGB GB - tight (22 GB recommended). Close other programs while the lab runs." }
else { Stop-Setup "RAM: $ramGB GB - the lite lab needs about 22 GB." }
$hv = [bool](Get-CimInstance Win32_ComputerSystem).HypervisorPresent
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
if ($hv -or $cpu.VirtualizationFirmwareEnabled) { Ok "Hardware virtualization enabled" }
else { Stop-Setup "Hardware virtualization is OFF. Enable Intel VT-x / AMD-V (SVM) in the BIOS/UEFI, then run this again." }
if ($hv) {
    Warn "Hyper-V is active (WSL2, Docker Desktop, Windows Sandbox or VBS use it)."
    Info "The lab works with it, but slower: it adapts itself (1 vCPU per VM, longer timeouts)."
    Info "For full speed you can turn it off (WSL2/Docker Desktop stop working until you turn it on again):"
    Info "    bcdedit /set hypervisorlaunchtype off     (then restart;  'auto' turns it back on)"
}

$haveWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue)
function Install-WithWinget($id, $name, $url) {
    if (-not $haveWinget) { Stop-Setup "winget is not available. Install $name from $url and run this again." }
    Info "Installing $name with winget (a few minutes)..."
    winget install --id $id -e --silent --accept-package-agreements --accept-source-agreements
    Update-SessionPath
}

# --- 2. Hypervisor --------------------------------------------------------------------
if ($Vmware) {
    Step "2/4 VMware Workstation"
    Ok "VMware Workstation $($vmw.Version)"
} else {
    Step "2/4 VirtualBox"
    $vbVer = $null
    if (Test-Path $VBoxManage) { $vbVer = (& $VBoxManage --version) -replace 'r.*', '' }
    if ($vbVer -and ([version]$vbVer -ge [version]'7.0')) {
        Ok "VirtualBox $vbVer"
    } elseif ($CheckOnly) {
        Bad "VirtualBox 7.x not installed"
    } else {
        if (Get-Process VirtualBox, VirtualBoxVM -ErrorAction SilentlyContinue) {
            Warn "VirtualBox is open. Close every VirtualBox window first (updating it while open breaks its network drivers)."
            Read-Host "       Press Enter when it is closed"
        }
        Install-WithWinget 'Oracle.VirtualBox' 'VirtualBox' 'https://www.virtualbox.org/wiki/Downloads'
        if (-not (Test-Path $VBoxManage)) { Stop-Setup "VirtualBox did not install. Install it from https://www.virtualbox.org and run this again." }
        Ok "VirtualBox $((& $VBoxManage --version) -replace 'r.*', '') installed"
    }
}

# --- 3. Vagrant -----------------------------------------------------------------------
Step "3/4 Vagrant"
Update-SessionPath
$vg = Get-Command vagrant -ErrorAction SilentlyContinue
$vgVer = if ($vg) { ((vagrant --version) -replace 'Vagrant ', '').Trim() } else { $null }
if ($vgVer -and ([version]$vgVer -ge [version]'2.4.0')) {
    Ok "Vagrant $vgVer"
} elseif ($CheckOnly) {
    Bad "Vagrant 2.4+ not installed"
} else {
    Install-WithWinget 'Hashicorp.Vagrant' 'Vagrant' 'https://developer.hashicorp.com/vagrant/install'
    $vg = Get-Command vagrant -ErrorAction SilentlyContinue
    if (-not $vg -and (Test-Path 'C:\Program Files\Vagrant\bin\vagrant.exe')) { $env:Path += ';C:\Program Files\Vagrant\bin' }
    if (-not (Get-Command vagrant -ErrorAction SilentlyContinue)) { Stop-Setup "Vagrant did not install. Install it from https://developer.hashicorp.com/vagrant/install and run this again." }
    Ok "Vagrant $(((vagrant --version) -replace 'Vagrant ', '').Trim()) installed"
    $script:NeedNewTerminal = $true
}

# --- 4. Vagrant VMware Utility, or VirtualBox clean-up -----------------------------------
if ($Vmware) {
    Step "4/4 Vagrant VMware Utility"
    # Before its installer, which also stops when it does not find VMware.
    $restart = $false
    if (Test-VmwareVisible $vmw) { }
    elseif ($CheckOnly) { Bad "Vagrant does not see this VMware Workstation yet" }
    else {
        Repair-VmwareRegistry $vmw | Out-Null
        if (-not (Test-VmwareVisible $vmw)) { Stop-Setup "Could not make VMware Workstation $($vmw.Version) visible to Vagrant (writing to the registry failed)." }
        Ok "VMware Workstation $($vmw.Version) made visible to Vagrant"
        $restart = $true
    }
    if (Get-VmwareUtilityService) { Ok "Already installed" }
    elseif ($CheckOnly) { Bad "Not installed" }
    else {
        $msi = Join-Path ([IO.Path]::GetTempPath()) "vagrant-vmware-utility-$VmwareUtilityVersion.msi"
        Info "Downloading version $VmwareUtilityVersion from releases.hashicorp.com..."
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -UseBasicParsing -Uri $VmwareUtilityUrl -OutFile $msi
        } catch { Stop-Setup "The download failed: $($_.Exception.Message)" }
        if ((Get-FileHash -Algorithm SHA256 -Path $msi).Hash -ne $VmwareUtilitySha256) {
            Remove-Item $msi -Force
            Stop-Setup "The downloaded file is not the one HashiCorp published (wrong SHA-256): it was deleted and not installed."
        }
        $p = Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /qn /norestart" -Wait -PassThru
        Remove-Item $msi -Force -ErrorAction SilentlyContinue
        if ($p.ExitCode -notin 0, 3010) { Stop-Setup "The installer failed (code $($p.ExitCode)). Install it by hand: https://developer.hashicorp.com/vagrant/downloads/vmware" }
        Ok "Vagrant VMware Utility $VmwareUtilityVersion installed"
    }
    $svc = Get-VmwareUtilityService
    if ($svc -and ($restart -or $svc.Status -ne 'Running') -and $isAdmin -and -not $CheckOnly) {
        Restart-Service $svc.Name -ErrorAction SilentlyContinue   # (starts it when it is stopped)
        $svc = Get-VmwareUtilityService
    }
    if ($svc -and $svc.Status -ne 'Running') { Warn "Its service is stopped. As administrator: Start-Service $($svc.Name)" }
} else {
    Step "4/4 VirtualBox clean-up"
    if (Test-Path $VBoxManage) {
        $inacc = & $VBoxManage list vms | Select-String 'inaccessible'
        if ($inacc) {
            Warn "VirtualBox has broken (<inaccessible>) VMs. Vagrant crashes on them:"
            $inacc | ForEach-Object { Info $_.Line }
            if (-not $CheckOnly) {
                $a = Read-Host "       Remove them from the VirtualBox list? Their files are NOT deleted. [y/N]"
                if ($a -match '^[yYsS]') {
                    $inacc | ForEach-Object { if ($_.Line -match '\{([0-9a-f-]+)\}') { & $VBoxManage unregistervm $Matches[1] | Out-Null } }
                    Ok "Broken entries removed"
                }
            }
        } else { Ok "No broken VMs in VirtualBox" }
    }
}

Banner "Done"
if (-not $NoPause) {   # standalone run; INSTALL.cmd carries on by itself
    if ($script:NeedNewTerminal) {
        Warn "Vagrant was just installed: open a NEW PowerShell window (or restart Windows if Vagrant asks) before the next step."
    }
    Info "Next step, from the lab folder:"
    Write-Host "       .\lab.cmd up" -ForegroundColor Green
}
if (-not $CheckOnly -and -not $NoPause) { Read-Host "Press Enter to close" }
exit 0

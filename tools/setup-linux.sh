#!/usr/bin/env bash
# =============================================================================
# Tenant 0 — Linux setup (Ubuntu/Debian). Installs the only two things the lab
# needs on this computer: a hypervisor and Vagrant. Ansible runs inside the lab.
# Normally launched with:  ./lab.sh setup            VirtualBox (default)
#                          ./lab.sh setup vmware     VMware Workstation Pro, which you
#                          install by hand first (its download asks for a free account);
#                          this adds what Vagrant needs to drive it.   Safe to run again.
# =============================================================================
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
PROVIDER="${1:-virtualbox}"
UTILITY_VERSION=1.0.24
UTILITY_DEB="vagrant-vmware-utility_${UTILITY_VERSION}-1_amd64.deb"
UTILITY_SHA256=08988b47123693f2d293a67dbd31bc221df5ce6549c125d9561dd88861da2cfe
if [[ -t 1 ]]; then G=$'\e[32m'; Y=$'\e[33m'; R=$'\e[31m'; B=$'\e[1;36m'; N=$'\e[0m'; else G=; Y=; R=; B=; N=; fi
step() { printf '\n%s» %s%s\n' "$B" "$*" "$N"; }
ok()   { printf '  %s✔%s %s\n' "$G" "$N" "$*"; }
warn() { printf '  %s!%s %s\n' "$Y" "$N" "$*"; }
die()  { printf '\n%s✘ %s%s\n' "$R" "$*" "$N" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

printf '\n%s== Tenant 0 — Linux setup ==%s\n' "$B" "$N"
[[ "$(uname -m)" == "x86_64" ]] || die "This lab needs an x86-64 (Intel/AMD) computer. Found: $(uname -m)."
. /etc/os-release
[[ "${ID:-}" == ubuntu || "${ID:-}" == debian || "${ID_LIKE:-}" == *debian* ]] \
  || die "Automatic setup supports Ubuntu/Debian. On $PRETTY_NAME install VirtualBox 7 and Vagrant 2.4+ with your package manager, then run ./lab.sh check."
grep -Eq '(vmx|svm)' /proc/cpuinfo || die "Hardware virtualization is off: enable Intel VT-x / AMD-V (SVM) in the BIOS/UEFI."
ok "$PRETTY_NAME, x86-64, virtualization enabled"
[[ "$PROVIDER" != vmware_desktop ]] || have vmrun \
  || die "VMware Workstation Pro is not installed. Download it (free, with a Broadcom account), install it and run this again: https://knowledge.broadcom.com/external/article?articleNumber=368734"

SUDO=""; if [[ $EUID -ne 0 ]]; then SUDO="sudo env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1"; echo "  Some steps need administrator rights: type your password if asked."; sudo -v; fi
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1   # no "restarting services" prompts/noise
vbox_version() { VBoxManage --version 2>/dev/null | grep -E '^[0-9]+\.' | tail -1 | sed 's/r.*//'; }
$SUDO apt-get update -qq
$SUDO apt-get install -y -qq curl gpg lsb-release ca-certificates >/dev/null
if [[ "$PROVIDER" == vmware_desktop ]]; then
  step "1/2 VMware Workstation"
  ok "$(vmware -v 2>/dev/null || echo 'VMware Workstation')"
else
  # VirtualBox builds a kernel module at install time: it needs this kernel's headers.
  OUTDATED_KERNEL=0
  if ! $SUDO apt-get install -y -qq dkms build-essential "linux-headers-$(uname -r)" >/dev/null 2>&1; then
    if apt-cache policy "linux-headers-$(uname -r)" 2>/dev/null | grep -q 'Candidate: (none)'; then
      OUTDATED_KERNEL=1   # running an old kernel whose headers left the archive
      warn "This computer runs an old kernel ($(uname -r)) and its headers are no longer available."
    else
      warn "Could not install the kernel headers for $(uname -r): VirtualBox may not be able to start VMs"
    fi
  fi

  step "1/2 VirtualBox"
  if have VBoxManage; then ok "VirtualBox $(vbox_version) already installed"
  else
    # Oracle's repository: always a current 7.x (distro packages lag behind).
    curl -fsSL https://www.virtualbox.org/download/oracle_vbox_2016.asc | $SUDO gpg --dearmor --yes -o /usr/share/keyrings/oracle-virtualbox.gpg
    echo "deb [arch=amd64 signed-by=/usr/share/keyrings/oracle-virtualbox.gpg] https://download.virtualbox.org/virtualbox/debian $(lsb_release -cs) contrib" \
      | $SUDO tee /etc/apt/sources.list.d/virtualbox.list >/dev/null
    $SUDO apt-get update -qq
    PKG=$(apt-cache search --names-only '^virtualbox-7\.[0-9]+$' | awk '{print $1}' | sort -V | tail -1)
    if [[ -n "$PKG" ]] && $SUDO apt-get install -y -qq "$PKG" >/dev/null; then ok "VirtualBox $(vbox_version) installed"
    elif $SUDO apt-get install -y -qq virtualbox >/dev/null; then ok "VirtualBox installed (distribution package)"
    else die "Could not install VirtualBox. Get it from https://www.virtualbox.org/wiki/Linux_Downloads and run this again."; fi
    $SUDO usermod -aG vboxusers "$USER" 2>/dev/null || true
  fi
  # The kernel module (vboxdrv) must be loaded, or no VM can start.
  if ! lsmod | grep -q '^vboxdrv'; then
    $SUDO /sbin/vboxconfig >/dev/null 2>&1 || true
  fi
  if lsmod | grep -q '^vboxdrv'; then ok "VirtualBox kernel module loaded"
  else
    warn "VirtualBox's kernel module (vboxdrv) is not loaded, so VMs can't start yet."
    if (( OUTDATED_KERNEL )); then
      warn "Fix: update the system and restart, then run this again:"
      warn "     sudo apt update && sudo apt full-upgrade -y && sudo reboot      then: ./lab.sh setup"
    elif mokutil --sb-state 2>/dev/null | grep -qi 'enabled'; then
      warn "Secure Boot is on: it blocks unsigned modules. Disable Secure Boot in the BIOS/UEFI, or sign the module (see virtualbox.org/manual, 'Secure Boot')."
    else
      warn "Fix: sudo apt install linux-headers-\$(uname -r) && sudo /sbin/vboxconfig   (then reboot)"
    fi
  fi
  if lsmod 2>/dev/null | grep -q '^kvm'; then
    warn "KVM is loaded: VirtualBox can't start VMs while another hypervisor uses VT-x."
    warn "Close other VMs (virt-manager, GNOME Boxes...) before './lab.sh up', or: sudo modprobe -r kvm_intel kvm_amd"
  fi
fi

step "2/2 Vagrant"
if have vagrant && [[ "$(printf '%s\n2.4.0\n' "$(vagrant --version | awk '{print $2}')" | sort -V | head -1)" == "2.4.0" ]]; then
  ok "Vagrant $(vagrant --version | awk '{print $2}') already installed"
else
  curl -fsSL https://apt.releases.hashicorp.com/gpg | $SUDO gpg --dearmor --yes -o /usr/share/keyrings/hashicorp.gpg
  echo "deb [signed-by=/usr/share/keyrings/hashicorp.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" \
    | $SUDO tee /etc/apt/sources.list.d/hashicorp.list >/dev/null
  $SUDO apt-get update -qq && $SUDO apt-get install -y -qq vagrant >/dev/null
  ok "Vagrant $(vagrant --version | awk '{print $2}') installed"
fi

if [[ "$PROVIDER" == vmware_desktop ]]; then
  step "Vagrant support for VMware"
  if [[ "$(dpkg-query -W -f='${Status}' vagrant-vmware-utility 2>/dev/null)" == "install ok installed" ]]; then ok "Vagrant VMware Utility already installed"
  else
    tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
    curl -fsSL -o "$tmp/$UTILITY_DEB" "https://releases.hashicorp.com/vagrant-vmware-utility/$UTILITY_VERSION/$UTILITY_DEB"
    echo "$UTILITY_SHA256  $tmp/$UTILITY_DEB" | sha256sum -c --quiet - || die "The downloaded utility is not the one HashiCorp published (wrong SHA-256): not installed."
    $SUDO dpkg -i "$tmp/$UTILITY_DEB" >/dev/null
    ok "Vagrant VMware Utility $UTILITY_VERSION installed"
  fi
  $SUDO systemctl start vagrant-vmware-utility || warn "Its service did not start: sudo systemctl status vagrant-vmware-utility"
  if vagrant plugin list 2>/dev/null | grep -q '^vagrant-vmware-desktop '; then ok "Vagrant plugin already installed"
  else vagrant plugin install vagrant-vmware-desktop; fi
fi

printf '\n%s== Done ==%s\n' "$B" "$N"
echo "  Next step:  ./lab.sh up"

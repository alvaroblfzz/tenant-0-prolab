#!/usr/bin/env bash
# =============================================================================
# Tenant 0 — one entry point for everything, on Linux and macOS (Intel).
# Only a hypervisor (VirtualBox, or VMware Workstation Pro on Linux) and Vagrant are
# needed on this computer: Ansible runs inside the lab. Run ./lab.sh with no
# arguments to see the menu.
# (On Windows use .\lab.ps1 from PowerShell — same commands.)
# =============================================================================
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT" || exit 1
export PROFILE="${PROFILE:-lite}"
# The bigger profile is asked for as "extended"; inside the lab it is "ampliado".
if [[ "$PROFILE" == "extended" ]]; then export PROFILE=ampliado; fi
PREFIX="${PTL_PREFIX:-PTL}"
EDGE_NET="$(tr '[:upper:]' '[:lower:]' <<<"$PREFIX")_edge"

if [[ -t 1 ]]; then G=$'\e[32m'; Y=$'\e[33m'; R=$'\e[31m'; B=$'\e[1;36m'; D=$'\e[2m'; N=$'\e[0m'; else G=; Y=; R=; B=; D=; N=; fi
banner() { printf '\n%s== %s ==%s\n' "$B" "$*" "$N"; }
step()   { printf '\n%s» %s%s\n' "$B" "$*" "$N"; }
ok()     { printf '  %s✔%s %s\n' "$G" "$N" "$*"; }
warn()   { printf '  %s!%s %s\n' "$Y" "$N" "$*"; }
bad()    { printf '  %s✘%s %s\n' "$R" "$N" "$*"; }
info()   { printf '  %s\n' "$*"; }
hint()   { printf '    %s→ %s%s\n' "$D" "$*" "$N"; }
die()    { printf '\n%s✘ %s%s\n' "$R" "$*" "$N" >&2; exit 1; }
have()   { command -v "$1" >/dev/null 2>&1; }
version_ge() { [[ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" == "$2" ]]; }

# --- hypervisor: VirtualBox (default) or VMware Workstation (Linux) ------------------
# Same order as the Vagrantfile: PTL_PROVIDER, the VMs that already exist in this folder,
# the choice saved by `setup|install|up vmware`, VirtualBox.
PROVIDER_FILE=.vagrant/ptl/provider
to_provider() {
  case "$(tr '[:upper:]' '[:lower:]' <<<"$1")" in
    virtualbox|vbox) echo virtualbox ;;
    vmware|vmware_desktop|vmware_workstation) echo vmware_desktop ;;
    *) return 1 ;;
  esac
}
provider_name() { [[ "$1" == vmware_desktop ]] && echo "VMware Workstation" || echo VirtualBox; }
provider_in_use() {
  local p
  for p in virtualbox vmware_desktop; do
    compgen -G ".vagrant/machines/*/$p/id" >/dev/null && { echo "$p"; return; }
  done
}
select_provider() {  # select_provider [name]: with a name, remember it for every later command
  local used; used=$(provider_in_use)
  if [[ -n "${1:-}" ]]; then
    PTL_PROVIDER=$(to_provider "$1") || die "Unknown hypervisor '$1': use virtualbox or vmware."
    export PTL_PROVIDER
  fi
  if [[ -n "${PTL_PROVIDER:-}" ]]; then
    PROVIDER=$(to_provider "$PTL_PROVIDER") || die "PTL_PROVIDER=$PTL_PROVIDER is not valid: use virtualbox or vmware."
  else
    PROVIDER="$used"
    [[ -z "$PROVIDER" && -f "$PROVIDER_FILE" ]] && PROVIDER=$(to_provider "$(head -1 "$PROVIDER_FILE")")
    PROVIDER="${PROVIDER:-virtualbox}"
  fi
  [[ -z "$used" || "$used" == "$PROVIDER" ]] \
    || die "This folder already holds a lab made with $(provider_name "$used"). Delete it first (./lab.sh destroy) or use another copy of the folder."
  [[ "$PROVIDER" == vmware_desktop && "$(uname -s)" == Darwin ]] \
    && die "On macOS the lab runs on VirtualBox only: the VMware option uses LAN segments, a VMware Workstation feature."
  if [[ -n "${1:-}" ]]; then mkdir -p "${PROVIDER_FILE%/*}"; echo "$PROVIDER" > "$PROVIDER_FILE"; fi
  VMWARE=0; [[ "$PROVIDER" == vmware_desktop ]] && VMWARE=1
  return 0
}

usage() {
  cat <<EOF

${B}Tenant 0${N} — vulnerable web + Active Directory pentesting lab

  ${B}Easiest:${N} ./lab.sh install   — does all of "First time" in one go
           ./lab.sh install vmware   — the same on VMware Workstation Pro (Linux)

  ${B}First time${N}
    ./lab.sh setup          install VirtualBox + Vagrant (only once); for VMware: setup vmware
    ./lab.sh check          check this computer is ready (changes nothing)
    ./lab.sh up             create and configure the lab (1-3 h the first time)
    ./lab.sh verify         check every layer works
    ./lab.sh info           URLs, how to connect your Kali, credentials

  ${B}Playing${N}
    ./lab.sh kali "<VM>"    plug your Kali VM into the lab network
    ./lab.sh snapshot       save the current state as 'clean'
    ./lab.sh reset          go back to the 'clean' snapshot
    ./lab.sh stop | start   power the lab off / on (keeps everything)
    ./lab.sh status         what is running

  ${B}Advanced${N}
    ./lab.sh provision      re-run the configuration (safe to repeat)
    ./lab.sh diagnose <log> explain a failed run from its log
    ./lab.sh destroy        delete the lab VMs (asks first)

  Bigger lab: PROFILE=extended ./lab.sh up   (needs ~38 GB RAM)
EOF
}

# --- check ---------------------------------------------------------------------
cmd_check() {
  local fails=0 warns=0 need_ram=22 need_disk=80 ram disk vhome v
  [[ "$PROFILE" == "ampliado" ]] && { need_ram=38; need_disk=110; }
  banner "Tenant 0 preflight (profile: $PROFILE, on $(provider_name "$PROVIDER"))"

  step "Hardware"
  [[ "$(uname -m)" == "x86_64" ]] && ok "x86-64 CPU" \
    || { bad "CPU is $(uname -m): the Windows VMs need x86-64"; hint "Apple Silicon Macs are not supported"; fails=$((fails+1)); }
  if [[ "$(uname -s)" == "Darwin" ]]; then ram=$(( $(sysctl -n hw.memsize) / 1024 / 1024 / 1024 ))
  else ram=$(awk '/MemTotal/ {printf "%d", $2/1024/1024 + 0.5}' /proc/meminfo); fi
  if   (( ram >= need_ram ));     then ok "RAM: $ram GB (need $need_ram)"
  elif (( ram >= need_ram - 3 )); then warn "RAM: $ram GB — tight (recommended $need_ram)"; warns=$((warns+1))
  else bad "RAM: $ram GB — not enough (need $need_ram)"; fails=$((fails+1)); fi
  vhome="${VAGRANT_HOME:-$HOME/.vagrant.d}"
  local box="$vhome/boxes/gusztavvargadr-VAGRANTSLASH-windows-server"   # <version>/[amd64/]<provider>
  compgen -G "$box/*/$PROVIDER" >/dev/null || compgen -G "$box/*/*/$PROVIDER" >/dev/null || need_disk=$((need_disk+25))
  [[ -f ".vagrant/machines/gw01/$PROVIDER/id" ]] && need_disk=10
  disk=$(df -Pk "$ROOT" | awk 'NR==2 {print int($4/1024/1024)}')
  (( disk >= need_disk )) && ok "Free disk: $disk GB (need $need_disk)" \
    || { bad "Free disk: $disk GB — need $need_disk"; hint "The lab needs ~80 GB (+25 GB the first time, for the downloads). Free up space, then run this again"; fails=$((fails+1)); }
  if [[ -r /proc/cpuinfo ]]; then
    grep -Eq '(vmx|svm)' /proc/cpuinfo && ok "Hardware virtualization (VT-x/AMD-V) enabled" \
      || { bad "Hardware virtualization is off"; hint "Enable Intel VT-x or AMD-V/SVM in the BIOS/UEFI"; fails=$((fails+1)); }
    if (( ! VMWARE )) && lsmod 2>/dev/null | grep -q '^kvm'; then
      warn "KVM is loaded: VirtualBox can't start VMs while another hypervisor uses VT-x"; hint "Close other VMs (virt-manager, GNOME Boxes...) or: sudo modprobe -r kvm_intel kvm_amd"; warns=$((warns+1))
    fi
  fi

  step "Tools"
  if (( VMWARE )); then
    if have vmrun; then ok "$(vmware -v 2>/dev/null || echo 'VMware Workstation')"
    else bad "VMware Workstation Pro is not installed"; hint "./lab.sh setup vmware"; fails=$((fails+1)); fi
    if have vmrun && ! lsmod 2>/dev/null | grep -q '^vmmon'; then
      bad "VMware's kernel module (vmmon) is not loaded: no VM can start"; hint "sudo vmware-modconfig --console --install-all"; fails=$((fails+1))
    fi
    if systemctl is-active -q vagrant-vmware-utility 2>/dev/null; then ok "Vagrant VMware Utility (service running)"
    else bad "The Vagrant VMware Utility is missing or stopped"; hint "./lab.sh setup vmware   (installed already? sudo systemctl start vagrant-vmware-utility)"; fails=$((fails+1)); fi
    if have vagrant && ! vagrant plugin list 2>/dev/null | grep -q '^vagrant-vmware-desktop '; then
      bad "The Vagrant plugin for VMware is not installed"; hint "./lab.sh setup vmware"; fails=$((fails+1))
    fi
  elif have VBoxManage; then
    v=$(VBoxManage --version 2>/dev/null | grep -E '^[0-9]+\.' | tail -1 | sed 's/r.*//')
    version_ge "${v:-0}" 7.0.0 && ok "VirtualBox $v" || { bad "VirtualBox '$v' is missing or older than 7.0"; hint "./lab.sh setup"; fails=$((fails+1)); }
    if [[ "$(uname -s)" == "Linux" ]] && ! lsmod 2>/dev/null | grep -q '^vboxdrv'; then
      bad "VirtualBox's kernel module (vboxdrv) is not loaded: no VM can start"
      hint "sudo apt install linux-headers-\$(uname -r) && sudo /sbin/vboxconfig   (then reboot)"
      hint "With Secure Boot on, disable it or sign the module (virtualbox.org manual, 'Secure Boot')"
      fails=$((fails+1))
    fi
    if VBoxManage list vms 2>/dev/null | grep -qi inaccessible; then
      bad "VirtualBox has broken (<inaccessible>) VMs — Vagrant crashes on them:"
      VBoxManage list vms | grep -i inaccessible | sed 's/^/      /'
      hint "Remove them from the list (files are kept): VBoxManage unregistervm <uuid>"; fails=$((fails+1))
    else ok "No broken VMs registered in VirtualBox"; fi
    if VBoxManage list vms 2>/dev/null | grep -q "\"$PREFIX-" && [[ ! -d .vagrant/machines ]]; then
      warn "VirtualBox already has $PREFIX-* VMs that this folder didn't create (another copy of the lab?)"
      hint "Run './lab.sh destroy' in that copy, or use another prefix: PTL_PREFIX=PTL2 ./lab.sh up"; warns=$((warns+1))
    fi
    for vm in $(VBoxManage list vms 2>/dev/null | grep -o "\"$PREFIX-[^\"]*\"" | tr -d '"'); do
      if VBoxManage showvminfo "$vm" --machinereadable 2>/dev/null | grep -q '^VMState="paused"'; then
        bad "$vm is PAUSED (VirtualBox pauses VMs when the disk fills up)"
        hint "Free disk space, then resume it from VirtualBox (Machine > Pause) and run the same command again"; fails=$((fails+1))
      fi
    done
  else bad "VirtualBox is not installed"; hint "./lab.sh setup"; fails=$((fails+1)); fi
  if have vagrant && version_ge "$(vagrant --version | awk '{print $2}')" 2.4.0; then ok "Vagrant $(vagrant --version | awk '{print $2}')"
  else bad "Vagrant 2.4+ not found"; hint "./lab.sh setup"; fails=$((fails+1)); fi

  step "Lab"
  [[ -f Vagrantfile && -f ansible/deploy/site.yml ]] && ok "Lab folder: $ROOT" || { bad "This doesn't look like the lab folder"; fails=$((fails+1)); }
  curl -fs --max-time 10 -o /dev/null https://registry.vagrant.gusztavvargadr.me/api/v2/vagrant/gusztavvargadr/windows-server && ok "Internet access (VM images server)" \
    || { warn "Can't reach registry.vagrant.gusztavvargadr.me — the first 'up' downloads the VM images from there (~25 GB)"; warns=$((warns+1)); }

  echo
  (( fails > 0 )) && { bad "$fails problem(s) to fix first (see the → lines). Then run this again."; return 1; }
  (( warns > 0 )) && warn "Ready, with $warns warning(s)." || ok "All good: this computer is ready for Tenant 0."
  return 0
}

# --- has the lab been configured? -----------------------------------------------
# Vagrant marks a VM as provisioned before its first configuration ends, so after a run
# that stopped half way a plain `vagrant up` skips that VM. Until a configuration has
# finished (for this profile), `up` configures again the VMs that already exist.
CONFIGURED_FILE=.vagrant/ptl/configured
configured() { [[ -f "$CONFIGURED_FILE" && "$(head -1 "$CONFIGURED_FILE" | tr -d '\r')" == "$PROFILE" ]]; }
mark_configured() { mkdir -p "$(dirname "$CONFIGURED_FILE")" && printf '%s\n' "$PROFILE" > "$CONFIGURED_FILE"; }
up_command() { if configured; then echo "vagrant up"; else echo "vagrant up --provision"; fi; }

# --- diagnose ------------------------------------------------------------------
diagnose() {  # diagnose <log> [failed]: "failed" when the run that wrote the log stopped
  local log="$1" failed="${2:-}" found=0 n i=0 re msg fixes
  step "What went wrong"
  n=$(grep -cv '^#' tools/diagnose.tsv)
  while IFS=$'\t' read -r re msg fixes; do
    [[ -z "$re" || "$re" == \#* ]] && continue
    i=$((i+1))
    (( i == n && found > 0 )) && break          # last row = generic fallback
    if grep -Eq "$re" "$log"; then
      found=$((found+1)); bad "$msg"
      # ("lab up" in the list becomes "./lab.sh up" here; the word "lab" elsewhere stays)
      IFS='|' read -ra fx <<<"$fixes"
      for f in "${fx[@]}"; do hint "$(sed -E 's#(^|[^[:alnum:]_./-])lab (setup|install|check|up|provision|verify|info|kali|snapshot|reset|stop|start|status|diagnose|destroy)\>#\1./lab.sh \2#g' <<<"$f")"; done
    fi
  done < tools/diagnose.tsv
  if (( found == 0 )); then
    if grep -qE 'fatal:|UNREACHABLE|^There was an error|^An error|Error' "$log"; then
      bad "Unknown error. The first failing lines were:"
      grep -nE 'fatal:|UNREACHABLE|^There was an error|^An error|Error' "$log" | head -5 | sed 's/^/    /'
    elif [[ -z "$failed" ]]; then ok "No errors found in this log."; return 0
    else
      bad "The run stopped, and this is not one of the failures the lab knows. Its last lines:"
      grep -v '^[[:space:]]*$' "$log" | tail -12 | sed 's/^/    /'
    fi
  fi
  echo; info "Full log: $log"
  info "Nothing is lost: fix the cause and run the same command again — finished steps are skipped."
}

run_logged() {  # run_logged <name> <command...>
  mkdir -p logs
  LOG="logs/$1-$(date +%Y%m%d-%H%M%S).log"; shift
  "$@" 2>&1 | tee "$LOG"
  local rc=${PIPESTATUS[0]}
  [[ $rc -eq 0 ]] && ! grep -Eq '(unreachable|failed)=[1-9]' "$LOG"
}

# What a temporary failure looks like in a log: a VM that did not answer, a timeout, a
# network blip. A task that really failed ("FAILED!") is not on this list: repeating it
# would only cost time.
TRANSIENT_RE='UNREACHABLE|[Tt]imed out|WinRMOperationTimeoutError|Connection (reset|aborted|refused)|SSH connection was reset|BrokenPipe|Max retries exceeded|No route to host|Temporary failure in name resolution|Could not resolve host|error occurred while downloading|Service Unavailable|PyPI did not deliver|available VMware adapters in use'

# run_retry <name> <command...>: run_logged, and when the run stopped on something
# temporary repeat the same command, at most twice. Finished steps are skipped, so each
# repeat carries on where the run stopped. Any other failure is returned at once.
run_retry() {
  local name="$1" tries=0; shift
  run_logged "$name" "$@" && return 0
  while (( tries < 2 )) && grep -Eq "$TRANSIENT_RE" "$LOG"; do
    tries=$((tries+1))
    warn "That run stopped on something usually temporary (a VM that did not answer, a timeout or a network blip)."
    info "Trying again (attempt $((tries+1)) of 3): finished steps are skipped."
    sleep "${PTL_RETRY_PAUSE:-30}"
    run_logged "$name-retry$tries" "$@" && return 0
  done
  return 1
}

# On VMware no port is forwarded: this computer opens the scoreboard at GW01's own address.
scoreboard_url() {
  (( VMWARE )) || { echo "http://127.0.0.1:8090/"; return; }
  local ip; ip=$(vagrant ssh-config gw01 2>/dev/null | awk '$1 == "HostName" {print $2; exit}')
  if [[ -n "$ip" ]]; then echo "http://$ip:8090/"; else echo "(start the lab and run ./lab.sh info again)"; fi
}

cmd_info() {
  local by_hand="VirtualBox → Kali → Settings → Network → Internal Network, name: $EDGE_NET"
  (( VMWARE )) && by_hand="VMware → Kali → Settings → Network Adapter → LAN segment: $EDGE_NET"
  cat <<EOF

  ${B}How to play${N}
    1. Plug your Kali into the lab (Kali powered off):   ./lab.sh kali "<name of your Kali VM>"
       (or by hand: $by_hand)
    2. Inside Kali, give it this IP:
         sudo nmcli con add type ethernet ifname eth0 con-name ptl ipv4.method manual \\
           ipv4.addresses 10.50.0.100/24 ipv4.gateway 10.50.0.1 && sudo nmcli con up ptl
    3. From Kali:
         Target website   http://10.50.0.1/
         Scoreboard       http://10.50.0.1:8090/     (13 objectives, 17 in extended — paste flags here)

  ${B}Organizers only${N}
         Scoreboard from this computer: $(scoreboard_url)
         This deployment's flags: soluciones/flags.txt  — never give it to players.
EOF
}

# --- Kali on VMware ---------------------------------------------------------------
# The lab networks are LAN segments: "pvn" adapters that see each other when they carry the
# same ID. The Vagrantfile writes the IDs to .vagrant/ptl/vmware-segments.txt.
vmx_with_segment() {  # vmx_with_segment <file.vmx> <id>: the .vmx with ethernet0 on that segment
  LC_ALL=C grep -aviE '^[[:space:]]*ethernet0\.(present|startConnected|connectionType|vnet|pvnID)[[:space:]]*=' "$1"
  printf 'ethernet0.present = "TRUE"\nethernet0.startConnected = "TRUE"\nethernet0.connectionType = "pvn"\nethernet0.pvnID = "%s"\n' "$2"
}
prefs_with_segment() {  # prefs_with_segment <preferences> <name> <id>: with the segment's name registered
  LC_ALL=C awk -v name="$2" -v id="$3" '
    { line[NR] = $0 }
    match($0, /^[ \t]*pref\.namedPVNs[0-9]+\.name[ \t]*=/) {
      n = $0; sub(/^[ \t]*pref\.namedPVNs/, "", n); sub(/\..*/, "", n); n += 0
      v = $0; sub(/^[^"]*"/, "", v); sub(/"[^"]*$/, "", v)
      if (n >= count) count = n + 1
      if (v == name) { slot = n; known = 1 }
    }
    END {
      if (!known) { slot = count; count++ }
      for (i = 1; i <= NR; i++)
        if (line[i] !~ ("^[ \t]*pref\\.namedPVNs(\\.count|" slot "\\.(name|pvnID))[ \t]*=")) print line[i]
      printf "pref.namedPVNs.count = \"%d\"\npref.namedPVNs%d.name = \"%s\"\npref.namedPVNs%d.pvnID = \"%s\"\n", count, slot, name, slot, id
    }' "$1"
}
library_vms() {  # library_vms <inventory.vmls>: "name<TAB>path" of the VMs in the library
  [[ -f "$1" ]] || return 0
  LC_ALL=C awk '
    match($0, /^vmlist[0-9]+\.(config|DisplayName)[ \t]*=/) {
      n = $0; sub(/^vmlist/, "", n); key = n; sub(/\..*/, "", n); sub(/^[0-9]+\./, "", key); sub(/[ \t]*=.*/, "", key)
      v = $0; sub(/^[^"]*"/, "", v); sub(/"[^"]*$/, "", v)
      if (key == "config") path[n] = v; else label[n] = v
    }
    END { for (n in path) if (path[n] ~ /\.vmx$/) print label[n] "\t" path[n] }' "$1" | sort
}
cmd_kali_vmware() {
  local vm="${1:-}" vmx id tmp cfg="$HOME/.vmware"
  if [[ -z "$vm" ]]; then
    info "Your VMware VMs:"; library_vms "$cfg/inventory.vmls" | grep -v "^$PREFIX-" | sed 's/^/    /'
    die "Usage: ./lab.sh kali \"<VM name, or the path of its .vmx file>\""
  fi
  id=$(sed -n "s/^$EDGE_NET=//p" .vagrant/ptl/vmware-segments.txt 2>/dev/null)
  [[ -n "$id" ]] || die "The lab network '$EDGE_NET' does not exist yet. Create the lab first: ./lab.sh up"
  if [[ -f "$vm" ]]; then vmx="$vm"; else vmx=$(library_vms "$cfg/inventory.vmls" | awk -F'\t' -v n="$vm" '$1 == n { print $2; exit }'); fi
  [[ "$vmx" == *.vmx && -f "$vmx" ]] || die "No VM called '$vm'. Run ./lab.sh kali to list them, or give the path of its .vmx file."
  pgrep -x vmware >/dev/null && die "Close the VMware Workstation window first (the lab keeps running), then run this again."
  vmrun -T ws list 2>/dev/null | grep -qxF "$(readlink -f "$vmx")" && die "Shut down '$vm' first (it is running)."
  grep -aqiE '^checkpoint\.vmState[[:space:]]*=[[:space:]]*"[^"]+"' "$vmx" && die "'$vm' is suspended: resume it, shut it down and run this again."
  [[ -f "$vmx.before-lab" ]] || cp -p "$vmx" "$vmx.before-lab"
  tmp=$(mktemp) && vmx_with_segment "$vmx" "$id" > "$tmp" && cat "$tmp" > "$vmx" || die "Could not change '$vmx'."
  if [[ -f "$cfg/preferences" ]]; then prefs_with_segment "$cfg/preferences" "$EDGE_NET" "$id" > "$tmp" && cat "$tmp" > "$cfg/preferences"; fi
  rm -f "$tmp"
  ok "'$vm' network adapter 1 → LAN segment '$EDGE_NET'"; info "Open VMware, start it and set its IP (./lab.sh info, step 2)."
}

cmd_kali() {
  local vm="${1:-}" state
  (( VMWARE )) && { cmd_kali_vmware "$vm"; return; }
  if [[ -z "$vm" ]]; then
    info "Your VirtualBox VMs:"; VBoxManage list vms | grep -v "\"$PREFIX-" | sed 's/^/    /'
    die "Usage: ./lab.sh kali \"<VM name>\""
  fi
  state=$(VBoxManage showvminfo "$vm" --machinereadable 2>/dev/null | sed -n 's/^VMState="\(.*\)"/\1/p')
  [[ -n "$state" ]] || die "No VM called '$vm'. Run ./lab.sh kali to list them."
  [[ "$state" =~ ^(poweroff|saved|aborted)$ ]] || die "Power off '$vm' first (it is $state)."
  VBoxManage modifyvm "$vm" --nic1 intnet --intnet1 "$EDGE_NET" || die "Could not change '$vm'."
  ok "'$vm' adapter 1 → Internal Network '$EDGE_NET'"; info "Start it and set its IP (./lab.sh info, step 2)."
}

created_vms() { vagrant status --machine-readable | awk -F, '$3=="state" && $4!="not_created" {print $2}'; }

# WSL is Linux inside Windows: it can't run VirtualBox's VMs itself, and the
# Windows script does the whole job without it. Send the user there.
if grep -qi microsoft /proc/version 2>/dev/null && [[ "${1:-}" != "diagnose" && "${1:-}" != "info" && -n "${1:-}" ]]; then
  die "You are inside WSL. Tenant 0 runs on Windows directly: open PowerShell in this folder and use  .\\lab.cmd ${1:-}  (WSL is not needed)."
fi

run_setup() { if [[ "$(uname -s)" == Darwin ]]; then bash tools/setup-macos.sh; else bash tools/setup-linux.sh "$PROVIDER"; fi; }

# The tests source this file to call its functions one by one.
[[ "${PTL_LAB_SH_LIB:-0}" == 1 ]] && return 0

case "${1:-}" in
  ""|-h|--help|help|diagnose) VMWARE=0 ;;
  setup|install|up) select_provider "${2:-}" ;;
  *) select_provider ;;
esac

case "${1:-}" in
  setup) run_setup; exit ;;
  check) cmd_check ;;
  install)
    banner "Tenant 0 — full install (one step)"
    info "1) installs $(provider_name "$PROVIDER") support + Vagrant if missing   2) builds the lab   3) checks it   4) shows how to play"
    run_setup || die "The setup did not finish (see above). Fix it and run ./lab.sh install again."
    hash -r
    bash "$ROOT/lab.sh" up || exit 1
    banner "Checking every layer"
    vagrant ssh gw01 -c "bash /vagrant/tools/verify-lab.sh"
    echo
    info "Next (recommended):  ./lab.sh snapshot  save this clean state, to go back with ./lab.sh reset" ;;
  up)
    cmd_check || die "Fix the problems above, then run ./lab.sh up again."
    banner "Bringing up Tenant 0 ($PROFILE, on $(provider_name "$PROVIDER"))"
    info "First time: it downloads ~25 GB (the VM images first, before any VM starts) and configures every VM. Expect 1-3 hours."
    info "You can leave it running, with this window open. Everything is also saved in logs/."
    info "(The warnings about IPs ending in .1 are expected: GW01 is the lab's router.)"
    if ! configured && [[ -n "$(provider_in_use)" ]]; then
      info "An earlier run did not finish: this one carries on, and configures again the VMs that exist."
    fi
    # shellcheck disable=SC2046
    if run_retry up $(up_command); then
      mark_configured
      banner "Tenant 0 is up"; cmd_info; echo
      info "Recommended now:"
      info "  ./lab.sh verify      confirm every layer"
      info "  ./lab.sh snapshot    save this clean state for quick resets"
    else diagnose "$LOG" failed; exit 1; fi ;;
  provision)
    banner "Re-running the lab configuration"
    if run_retry provision vagrant provision --provision-with lab-ip,controller,lab; then mark_configured; ok "Configuration finished without errors"
    else diagnose "$LOG" failed; exit 1; fi ;;
  verify)   vagrant ssh gw01 -c "bash /vagrant/tools/verify-lab.sh" ;;
  info)     cmd_info ;;
  kali)     shift; cmd_kali "${1:-}" ;;
  snapshot)
    banner "Saving snapshot 'clean' (stops the lab for a moment)"
    vms=$(created_vms); [[ -n "$vms" ]] || die "There is no lab yet. Create it with: ./lab.sh up"   # (with no names, `vagrant up` would create one)
    vagrant halt; vagrant snapshot save -f clean; rc=$?
    # shellcheck disable=SC2086
    info "Starting the lab again..."; vagrant up --no-provision $vms >/dev/null; up=$?
    [[ $rc -eq 0 ]] || die "The snapshot failed (see above)."
    [[ $up -eq 0 ]] || die "The snapshot is saved, but the lab did not start again. Start it with: ./lab.sh start"
    ok "Saved. Go back to it anytime with: ./lab.sh reset" ;;
  reset)
    banner "Restoring snapshot 'clean'"; bad=()
    vms=$(created_vms); [[ -n "$vms" ]] || die "There is no lab yet. Create it with: ./lab.sh up"
    for vm in $vms; do vagrant snapshot restore --no-provision "$vm" clean || bad+=("$vm"); done
    (( ${#bad[@]} == 0 )) || die "Not restored: ${bad[*]} (no 'clean' snapshot? Save one with: ./lab.sh snapshot)"
    ok "Lab back to its clean state" ;;
  stop)     vagrant halt ;;
  start)    vms=$(created_vms); [[ -n "$vms" ]] || die "There is no lab yet. Create it with: ./lab.sh up"; vagrant up --no-provision $vms ;;
  status)   vagrant status ;;
  diagnose) shift; [[ -f "${1:-}" ]] || die "Usage: ./lab.sh diagnose <log file>   (logs are in logs/)"; diagnose "$1" ;;
  destroy)
    warn "This deletes the lab VMs (the downloaded boxes are kept)."
    read -r -p "  Type 'delete' to confirm: " a; [[ "$a" == "delete" ]] || die "Cancelled."
    # The flags are saved per lab (.vagrant/ptl/flags.json) so re-applying one play never
    # desyncs the scoreboard; a destroyed lab must not hand its flags to the next one.
    vagrant destroy -f && rm -f .vagrant/ptl/flags.json "$CONFIGURED_FILE" && ok "Lab deleted. './lab.sh up' builds a fresh one (with new flags)." ;;
  ""|-h|--help|help) usage ;;
  *) usage; die "Unknown command: $1" ;;
esac

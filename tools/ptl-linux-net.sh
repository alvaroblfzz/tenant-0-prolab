#!/usr/bin/env bash
# =============================================================================
# Tenant 0 — lab addresses of a Linux VM on VMware (Vagrant shell provisioner, as root).
#
# On VirtualBox, Vagrant configures the lab NICs itself (private_network). On VMware the
# lab networks are LAN segments, which Vagrant knows nothing about, so this script does it:
#   ptl-linux-net.sh <mac>=<ip>/<prefix> [...] [--isolate-nat]
#
# Each NIC is found by its MAC (fixed in the Vagrantfile), never by its name: VMware's PCI
# order can change the ethN names. The addresses go into their own netplan file, so they
# survive a reboot.
#
# --isolate-nat: on VirtualBox every VM has a private NAT; on VMware all of them share ONE
# NAT network (vmnet8), so a player who owns WEB01 could reach the domain controller
# directly and skip the pivots. This drops all traffic with the other VMs of that network
# (the host, the gateway and the DHCP server still work). The Windows VMs do the same with
# their firewall (tools/ptl-win-ip.ps1). Safe to run again.
#
# That isolation is a set of blackhole routes, and two things keep it in place:
#   - systemd-networkd deletes every route it did not add itself whenever it configures a
#     NIC again, and it does so a few seconds after each start of the lab: WEB01 came back
#     from `lab stop` + `lab start` reachable by the other VMs. ManageForeignRoutes=no
#     stops that.
#   - a timer runs the guard again every minute: whatever else removes a route, it returns.
# =============================================================================
set -euo pipefail

NETPLAN=/etc/netplan/60-ptl-lab.yaml
ISOLATE=0
PAIRS=()
for a in "$@"; do
  if [[ "$a" == "--isolate-nat" ]]; then ISOLATE=1; else PAIRS+=("$a"); fi
done
(( ${#PAIRS[@]} )) || { echo "usage: $0 <mac>=<ip>/<prefix> [...] [--isolate-nat]" >&2; exit 2; }

# --- 1. addresses -------------------------------------------------------------------
tmp=$(mktemp)
{
  echo "# Managed by tools/ptl-linux-net.sh (Tenant 0 on VMware)."
  echo "network:"
  echo "  version: 2"
  echo "  ethernets:"
  i=0
  for p in "${PAIRS[@]}"; do
    i=$((i+1))
    printf '    ptl-lab%d:\n      match:\n        macaddress: "%s"\n      dhcp4: false\n      optional: true\n      addresses: ["%s"]\n' \
      "$i" "${p%%=*}" "${p#*=}"
  done
} > "$tmp"
up() { ip -4 -o addr show | grep -qF " $1 "; }
all_up() { local p; for p in "${PAIRS[@]}"; do up "${p#*=}" || return 1; done; }
if ! cmp -s "$tmp" "$NETPLAN" || ! all_up; then
  install -m 600 "$tmp" "$NETPLAN"
  netplan apply
  echo "[PTL] lab addresses written to $NETPLAN"
fi
rm -f "$tmp"

missing=()
for p in "${PAIRS[@]}"; do
  ip="${p#*=}"
  for _ in $(seq 1 30); do
    up "$ip" && continue 2
    sleep 1
  done
  missing+=("$ip (NIC ${p%%=*})")
done
if (( ${#missing[@]} )); then
  echo "[PTL] these lab addresses did not come up: ${missing[*]}" >&2
  ip -br link >&2
  exit 1
fi
echo "[PTL] lab addresses up: ${PAIRS[*]#*=}"

# --- 2. no VM-to-VM traffic over the shared NAT network -------------------------------
(( ISOLATE )) || exit 0
KEEP=/etc/systemd/networkd.conf.d/10-ptl-foreign-routes.conf
keep=$'# Tenant 0 (tools/ptl-linux-net.sh): leave the routes of ptl-nat-guard alone.\n[Network]\nManageForeignRoutes=no'
if [[ "$(cat "$KEEP" 2>/dev/null)" != "$keep" ]]; then
  mkdir -p "${KEEP%/*}"
  printf '%s\n' "$keep" > "$KEEP"
  systemctl restart systemd-networkd      # it reads that file only when it starts
  echo "[PTL] systemd-networkd keeps the routes it did not add ($KEEP)"
fi
cat > /usr/local/sbin/ptl-nat-guard <<'PY'
#!/usr/bin/env python3
"""Drop all traffic with the other VMs of VMware's shared NAT network (vmnet8).

Written by tools/ptl-linux-net.sh. Blackhole routes for every address of the NAT subnet
except this VM, the host (first address), the gateway, the DNS and the DHCP server.
"""
import ipaddress
import json
import subprocess
import sys
import time


def peer_networks(own, allowed):
    """Smallest list of networks covering own's subnet minus own and the allowed hosts."""
    iface = ipaddress.ip_interface(own)
    net = iface.network
    # network, first host (the PC), last host (VMware's DHCP) and broadcast stay reachable
    keep = {net[0], net[1], net[-2], net[-1], iface.ip}
    keep |= {a for a in map(ipaddress.ip_address, allowed) if a in net}
    out, start = [], None
    for host in net:
        if host in keep:
            if start is not None:
                out += ipaddress.summarize_address_range(start, host - 1)
                start = None
        elif start is None:
            start = host
    return [str(n) for n in out]


def run(*cmd):
    return subprocess.run(cmd, capture_output=True, text=True)


def blackholes():
    """The networks that have a blackhole route right now."""
    routes = json.loads(run("ip", "-j", "-4", "route", "show", "type", "blackhole").stdout or "[]")
    return {ipaddress.ip_network(r["dst"]) for r in routes if r.get("dst")}


def main():
    for _ in range(60):                     # at boot, wait for the NAT address
        routes = json.loads(run("ip", "-j", "-4", "route", "show", "default").stdout or "[]")
        routes = [r for r in routes if r.get("gateway") and r.get("dev")]
        if routes:
            dev, gateway = routes[0]["dev"], routes[0]["gateway"]
            info = json.loads(run("ip", "-j", "-4", "addr", "show", "dev", dev).stdout or "[]")
            own = [f'{a["local"]}/{a["prefixlen"]}' for i in info for a in i.get("addr_info", [])]
            if own:
                break
        time.sleep(3)
    else:
        print("<5>[PTL] no NAT address found: nothing to isolate")
        return 0
    dns = run("resolvectl", "dns", dev).stdout.split()
    allowed = [gateway] + [d for d in dns if d.count(".") == 3]
    peers = peer_networks(own[0], allowed)
    have = blackholes()
    missing = [net for net in peers if ipaddress.ip_network(net) not in have]
    for net in missing:
        run("ip", "route", "replace", "blackhole", net)
    run("sysctl", "-qw", f"net.ipv6.conf.{dev}.disable_ipv6=1")
    if missing:   # "<5>" = notice: the unit logs nothing below that (it runs every minute)
        print(f"<5>[PTL] {dev} ({own[0]}): no traffic with the other VMs of the NAT network "
              f"({len(missing)} of {len(peers)} routes were missing)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
PY
chmod 755 /usr/local/sbin/ptl-nat-guard
cat > /etc/systemd/system/ptl-nat-guard.service <<'U'
[Unit]
Description=Tenant 0: no VM-to-VM traffic over the management (NAT) network
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ptl-nat-guard
# It runs every minute: only what it had to put back is worth a line in the journal.
LogLevelMax=notice

[Install]
WantedBy=multi-user.target
U
cat > /etc/systemd/system/ptl-nat-guard.timer <<'U'
[Unit]
Description=Tenant 0: keep the management (NAT) network isolation in place

[Timer]
OnBootSec=30s
OnUnitActiveSec=1min
AccuracySec=10s
Unit=ptl-nat-guard.service

[Install]
WantedBy=timers.target
U
systemctl daemon-reload
systemctl enable -q ptl-nat-guard.service ptl-nat-guard.timer
systemctl restart ptl-nat-guard.service
systemctl restart ptl-nat-guard.timer
routes=$(ip -4 route show type blackhole | wc -l)
if (( routes )); then
  echo "[PTL] no traffic with the other VMs of the NAT network ($routes routes, re-checked every minute)"
else
  echo "[PTL] the NAT network is not isolated yet (no route in place): the timer keeps trying" >&2
fi

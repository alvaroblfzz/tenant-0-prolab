#!/usr/bin/env bash
# =============================================================================
# Runs INSIDE GW01 (the Ansible controller): checks every layer of the lab and
# says how to fix what fails. Called by `lab verify` (lab.sh / lab.ps1).
# =============================================================================
set -uo pipefail
cd /vagrant || exit 1
export ANSIBLE_CONFIG=ansible.cfg ANSIBLE_HOST_KEY_CHECKING=False ANSIBLE_DEPRECATION_WARNINGS=False
INV=ansible/deploy/inventory/vagrant.yml
if [[ -t 1 ]]; then G=$'\e[32m'; R=$'\e[31m'; Y=$'\e[33m'; D=$'\e[2m'; N=$'\e[0m'; else G=; R=; Y=; D=; N=; fi
FAIL=0
chk() { # chk "label" <0|1> "fix..."
  if [[ "$2" == 1 ]]; then printf '  %s✔%s %s\n' "$G" "$N" "$1"
  else printf '  %s✘%s %s\n' "$R" "$N" "$1"; shift 2; for h in "$@"; do printf '    %s→ %s%s\n' "$D" "$h" "$N"; done; FAIL=$((FAIL+1)); fi
}
q() { ansible -i "$INV" "$@" 2>/dev/null; }
has() { grep -q "$1" <<<"$2" && echo 1 || echo 0; }

echo "== Checking every layer =="
out=$(q all -m ansible.builtin.ping -o 2>/dev/null; q windows -m ansible.windows.win_ping -o 2>/dev/null)
for h in $(ansible-inventory -i "$INV" --list 2>/dev/null | python3 -c 'import json,sys; print(" ".join(json.load(sys.stdin)["_meta"]["hostvars"]))'); do
  chk "$h reachable from the controller" "$(grep -q "^$h | SUCCESS" <<<"$out" && echo 1 || echo 0)" "Is it running? lab status / lab start"
done

out=$(q gw01 -b -m ansible.builtin.shell -a 'nft list tables; docker ps --filter name=scoreboard --format x')
chk "GW01 firewall (nftables) loaded" "$(has 'table inet filter' "$out")" "lab provision"
chk "Scoreboard running on GW01" "$(grep -qx x <<<"$out" && echo 1 || echo 0)" "lab provision"

# submit.php runs as www-data inside the container: it has to be able to read the key,
# or every flag is refused with "config" and no objective can ever be validated.
out=$(q gw01 -b -m ansible.builtin.shell -a 'docker exec -u www-data $(docker ps -qf name=scoreboard | head -1) php -r '"'"'$m=json_decode((string)@file_get_contents(getenv("FLAGS_FILE")),true); echo is_array($m)?"KEY_ENTRIES=".count($m):"KEY_UNREADABLE";'"'"'')
chk "Scoreboard can read this deployment's flag key (as www-data)" "$(grep -qE 'KEY_ENTRIES=[1-9]' <<<"$out" && echo 1 || echo 0)" "lab provision (role gw01_scoreboard: flags.json must be readable by the container user)"

n=$(q web01 -b -m ansible.builtin.shell -a 'docker ps -q | wc -l' | tail -1 | tr -dc 0-9)
chk "Web containers on WEB01: ${n:-0} up (expected 7)" "$([[ ${n:-0} -ge 7 ]] && echo 1 || echo 0)" "lab provision"

# The sites are told apart by name (web/proxy/default.conf): the bare IP redirects to the
# provider's site and every name in that file answers 200. The names are not printed:
# whoever runs this may be about to play.
ok=0
if [[ "$(curl -s -m 10 -o /dev/null -w '%{http_code} %{redirect_url}' http://10.10.50.10/)" == "302 http://tenant0.lab/" ]]; then
  ok=1
  for n in $(sed -n 's/^ *server_name \([a-z0-9.-]*\);.*/\1/p' web/proxy/default.conf); do
    [[ "$(curl -s -m 10 -o /dev/null -w '%{http_code}' -H "Host: $n" http://10.10.50.10/)" == 200 ]] || ok=0
  done
fi
chk "WEB01 answers by name, and the bare IP redirects" "$ok" "lab provision (re-creates the web containers)"

# WEB01 answers the players' network, and reaches the domain, only through GW01. Those
# routes were once lost at every restart (docs/lessons-learned.md) while every other check
# stayed green: the sites were up and no player could open them.
out=$(q web01 -m ansible.builtin.shell -a 'for n in {{ lab_routes | join(" ") }}; do [ -n "$(ip -4 route show exact $n via {{ lab_gateway }})" ] || echo "PTL_NO_ROUTE $n"; done; echo PTL_ROUTES_CHECKED')
gone=$(grep -o 'PTL_NO_ROUTE [0-9./]*' <<<"$out" | cut -d' ' -f2 | paste -sd' ')
chk "WEB01 routes the lab networks through GW01" "$([[ "$out" == *PTL_ROUTES_CHECKED* && -z "$gone" ]] && echo 1 || echo 0)" \
  "lab provision (role lab_routing)${gone:+: no route to $gone}" "Until then: vagrant ssh web01 -c 'sudo systemctl restart ptl-lab-routes'"
# ... and from where a player stands: GW01 opens the site from its own address on the edge
# network, so WEB01's answer has to find its way back there.
code=$(curl -s -m 10 --interface 10.50.0.1 -o /dev/null -w '%{http_code}' http://10.10.50.10/)
chk "WEB01 answers the players' network (10.50.0.0/24)" "$([[ "$code" == 302 ]] && echo 1 || echo 0)" \
  "lab provision (roles lab_routing and gw01_firewall)" "Until then: vagrant ssh web01 -c 'sudo systemctl restart ptl-lab-routes'"

# The foothold flag is written by the Aether entrypoint at start: a malformed value
# (e.g. a stray brace) would never validate on the scoreboard.
out=$(q web01 -b -m ansible.builtin.shell -a 'docker exec $(docker ps -qf name=aether | head -1) cat /var/www/foothold.flag')
chk "Foothold flag (obj-03) well formed in the Aether container" "$(grep -qE '^TENANT0\{[^{}]+\}$' <<<"$out" && echo 1 || echo 0)" "lab provision (re-creates the web containers)"

out=$(q web01 -b -m ansible.builtin.shell -a 'test -e /vagrant && echo SHARED || echo PRIVATE')
chk "Repo/flags NOT shared into WEB01" "$(has PRIVATE "$out")" "The Vagrantfile must disable synced folders for every VM but GW01"

# The boxes ship world-known logins; the deploy's last step (mgmt_hardening) must
# have closed them, or a player on the pivot skips the whole chain.
out=$(q linux -b -m ansible.builtin.shell -a 'sshd -T 2>/dev/null | grep -i "^passwordauthentication"')
chk "SSH password logins disabled on the Linux VMs" "$( (grep -qi 'passwordauthentication no' <<<"$out" && ! grep -qi 'passwordauthentication yes' <<<"$out") && echo 1 || echo 0)" "lab provision (role mgmt_hardening)"
out=$(q windows -m ansible.windows.win_ping -o -e ansible_password=vagrant)
chk "Windows VMs refuse the factory password 'vagrant'" "$(grep -q SUCCESS <<<"$out" && echo 0 || echo 1)" "lab provision (role mgmt_hardening rotates it: domain logins -> .vagrant/ptl/mgmt-password, each member -> .vagrant/ptl/mgmt-password-<vm>)"

# Each member keeps a local management password of its own: if one accepted the
# DOMAIN management password, a SAM dump there would be a domain-admin hash.
out=$(q 'windows:!dcs' -m ansible.windows.win_ping -o -e "ansible_password={{ ptl_mgmt_password }}")
chk "Windows members do not share the domain management password" "$(grep -q SUCCESS <<<"$out" && echo 0 || echo 1)" "lab provision (role mgmt_hardening, per-member .vagrant/ptl/mgmt-password-<vm>)"

# On VMware all the VMs share one NAT network (on VirtualBox each has its own). If they
# answered each other there, WEB01 would reach the DC without any pivot. GW01 tries it: it
# is the only VM left out of that isolation, just to be able to check it.
if [[ "$(systemd-detect-virt 2>/dev/null)" == vmware ]]; then
  ips=$(q windows -m ansible.windows.win_shell -a "(Get-NetIPAddress -AddressFamily IPv4).IPAddress"
        q web01 -m ansible.builtin.command -a 'hostname -I')
  nat=$(python3 - "$ips" <<'PY'
import ipaddress, json, re, subprocess, sys
ip = lambda *a: json.loads(subprocess.run(("ip", "-j", "-4") + a, capture_output=True, text=True).stdout or "[]")
dev = next(r["dev"] for r in ip("route", "show", "default") if r.get("gateway"))
own = ip("addr", "show", "dev", dev)[0]["addr_info"][0]
net = ipaddress.ip_interface(f'{own["local"]}/{own["prefixlen"]}').network
found = {a for a in re.findall(r"(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?![\d.])", sys.argv[1])}
print(*sorted(a for a in found if ipaddress.ip_address(a) in net and a != own["local"]))
PY
)
  open=""
  for ip in $nat; do for port in 22 80 445 5985; do
    timeout 2 bash -c "</dev/tcp/$ip/$port" 2>/dev/null && open+=" $ip:$port"
  done; done
  chk "VMs isolated from each other on VMware's NAT network" "$([[ -n "$nat" && -z "$open" ]] && echo 1 || echo 0)" "lab provision (tools/ptl-win-ip.ps1 and tools/ptl-linux-net.sh)${open:+: these still answer:$open}"
fi

out=$(q dc01 -m ansible.windows.win_shell -a '(Get-ADDomain).DNSRoot; $env:COMPUTERNAME')
chk "Domain corp.purplelab.internal on DC01" "$(has corp.purplelab.internal "$out")" "lab provision"
chk "Domain controller named DC01" "$(has '^DC01' "$out")" "lab provision"

out=$(q ws01 -m ansible.windows.win_shell -a '(Get-CimInstance Win32_ComputerSystem).Domain; (Resolve-DnsName corp.purplelab.internal -Type A).IPAddress')
chk "WS01 joined to the domain" "$(has corp.purplelab.internal "$out")" "lab provision"
chk "Domain DNS answers only the lab IP (10.10.10.10)" "$( (grep -q 10.10.10.10 <<<"$out" && ! grep -oE '([0-9]+\.){3}[0-9]+' <<<"$out" | grep -qvE '^10\.10\.10\.1[01]$') && echo 1 || echo 0)" "lab provision (re-applies the DNS fix on DC01)"

out=$(q fs01 -m ansible.windows.win_shell -a '(Get-CimInstance Win32_ComputerSystem).Domain; (Get-SmbShare -Name Deploy,HostingBackups -ErrorAction SilentlyContinue).Name')
chk "FS01 joined to the domain" "$(has corp.purplelab.internal "$out")" "lab provision"
chk "FS01 shares Deploy and HostingBackups published" "$( (grep -q '^Deploy' <<<"$out" && grep -q '^HostingBackups' <<<"$out") && echo 1 || echo 0)" "lab provision (role fs01_deploy_share)"

# The tenant backup job runs every 2 minutes as root and pushes to FS01 with the
# domain account in /root/.smbcredentials: its last run must have shipped. (Any run that
# ever shipped used to be enough, and the check stayed green while WEB01 had no route to
# FS01.) Right after a start FS01 may not be up yet for that run: the next ones get a chance.
out=$(q web01 -b -m ansible.builtin.shell -a 'test -f /etc/cron.d/ptl-tenant-backup && echo PTL_CRON; for i in $(seq 1 16); do last=$(grep -E "shipped to|ship to .* FAILED" /var/log/ptl-tenant-backup.log 2>/dev/null | tail -1); case "$last" in *"shipped to"*) echo PTL_SHIPPED; break ;; esac; sleep 10; done')
chk "WEB01 tenant backup job scheduled (root cron)" "$(has PTL_CRON "$out")" "lab provision (role web01_backup_hook)"
chk "WEB01 backup job reaches FS01 as svc-webbackup" "$(has PTL_SHIPPED "$out")" "Its last runs did not ship (waited for them): check /var/log/ptl-tenant-backup.log on WEB01, WEB01's routes above and the FS01 share"

echo
if [[ $FAIL -eq 0 ]]; then printf '  %s✔ Everything works.%s Next: lab info\n' "$G" "$N"; else printf '  %s✘ %s check(s) failed — see the → lines.%s\n' "$R" "$FAIL" "$N"; exit 1; fi

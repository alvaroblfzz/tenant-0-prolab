#!/usr/bin/env bash
# The routes a Linux VM of the lab needs are still there after a restart, on a real systemd.
#
# Two sets of routes are added from outside systemd-networkd, and both were lost at every
# start of the lab (docs/lessons-learned.md):
#   - on VMware, the blackhole routes that keep WEB01 away from the other VMs on the shared
#     NAT network (tools/ptl-linux-net.sh --isolate-nat). systemd-networkd deletes the routes
#     it did not add whenever it configures a NIC again;
#   - on both hypervisors, WEB01's routes to the players' network and the domain through
#     GW01 (role lab_routing). When networkd configures the lab NIC again it puts its address
#     back, and the kernel drops every route through a NIC that loses its last address. The
#     timer that had to put them back never ran a second time.
#
# This runs both, as the lab does, inside an Ubuntu 24.04 container whose init is systemd
# (the systemd of the lab's VMs) with a NIC that systemd-networkd manages, and checks that
# the routes survive what removed them, come back when something else removes them, and are
# there after a restart. Needs Docker (a privileged container) and Ansible. No VM is created.
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd); T=$(mktemp -d)
NAME="ptl-routes-test-$$"
trap 'docker rm -f "$NAME" >/dev/null 2>&1; rm -rf "$T"' EXIT
docker info >/dev/null 2>&1 || { echo "routes: Docker is not available"; exit 1; }
command -v ansible-playbook >/dev/null || { echo "routes: Ansible is not installed"; exit 1; }

fails=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; fails=$((fails+1)); }
in_vm() { docker exec "$NAME" bash -c "$1"; }
blackholes() { in_vm 'ip -4 route show type blackhole | wc -l'; }
GW=10.10.50.1; NETS="10.10.10.0/24 10.10.20.0/24 10.10.40.0/24 10.50.0.0/24"
lab_routes() { in_vm "n=0; for net in $NETS; do [ -n \"\$(ip -4 route show exact \$net via $GW)\" ] && n=\$((n+1)); done; echo \$n"; }
wait_for() { local want=$1 what=$2 tries=${3:-28} i; for i in $(seq 1 "$tries"); do [[ "$($what)" == "$want" ]] && return 0; sleep 3; done; return 1; }

# An Ubuntu 24.04 with systemd as init and a pair of NICs. systemd-networkd gives one of
# them WEB01's lab address, from a unit named as netplan names the ones it writes.
cat > "$T/Dockerfile" <<'D'
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive container=docker
RUN apt-get update -q && apt-get install -y -q --no-install-recommends \
      systemd systemd-resolved iproute2 python3 >/dev/null \
 && systemctl enable systemd-networkd systemd-resolved >/dev/null 2>&1 \
 && printf '[NetDev]\nName=vlab0\nKind=veth\n[Peer]\nName=vlab1\n' > /etc/systemd/network/10-lab.netdev \
 && printf '[Match]\nName=vlab0\n[Network]\nAddress=10.10.50.10/24\n' > /etc/systemd/network/10-netplan-eth1.network \
 && printf '[Match]\nName=vlab1\n[Network]\nLinkLocalAddressing=no\n' > /etc/systemd/network/11-peer.network
STOPSIGNAL SIGRTMIN+3
CMD ["/usr/lib/systemd/systemd"]
D
docker build -q -t ptl-routes-test "$T" >/dev/null || { echo "routes: the test image could not be built"; exit 1; }
docker run -d --name "$NAME" --privileged --tmpfs /run --tmpfs /run/lock ptl-routes-test >/dev/null \
  || { echo "routes: the container did not start"; exit 1; }
booted() {
  local i
  for i in $(seq 1 60); do
    in_vm 'systemctl is-active -q systemd-networkd && networkctl list --no-pager 2>/dev/null | grep -Eq "vlab0 .* configured"' 2>/dev/null && return 0
    sleep 1
  done
  return 1
}
booted || { echo "routes: systemd did not start in the container"; docker logs "$NAME" 2>&1 | tail -5; exit 1; }
echo "  note $(in_vm 'networkctl --version | head -1'), in $(in_vm '. /etc/os-release; echo "$PRETTY_NAME"')"

# ------------------------------------------------------------------------------------
echo "NAT isolation (tools/ptl-linux-net.sh --isolate-nat)"
# The part of the script under test: everything from "--- 2." on, as root, as on a VM.
{ echo 'set -euo pipefail'; sed -n '/^# --- 2\. no VM-to-VM traffic/,$p' "$ROOT/tools/ptl-linux-net.sh" | grep -v '^(( ISOLATE )) || exit 0$'; } > "$T/isolate.sh"
grep -q 'ptl-nat-guard.timer' "$T/isolate.sh" || { echo "routes: the isolation part of ptl-linux-net.sh changed its shape"; exit 1; }
docker cp "$T/isolate.sh" "$NAME:/root/isolate.sh" >/dev/null

# What this is about, seen here: one foreign route, and networkd configures the NIC again.
in_vm 'ip route replace blackhole 192.0.2.0/24; networkctl reconfigure vlab0; sleep 4'
if [[ "$(blackholes)" == 0 ]]; then ok "(the fault is real here: networkd deletes a route it did not add)"
else bad "this systemd keeps foreign routes by itself: the test no longer shows the fault"; in_vm 'ip route del blackhole 192.0.2.0/24'; fi

out=$(in_vm 'bash /root/isolate.sh' 2>&1); rc=$?
n=$(blackholes)
[[ $rc == 0 && $n -gt 0 ]] && ok "the isolation goes in ($n routes)" || { bad "the isolation did not go in (exit $rc, $n routes)"; echo "$out" | sed 's/^/       /'; }
[[ "$(in_vm 'grep -v "^#" /etc/systemd/networkd.conf.d/10-ptl-foreign-routes.conf | paste -sd"|"')" == "[Network]|ManageForeignRoutes=no" ]] \
  && ok "networkd is told to leave foreign routes alone" || bad "networkd's setting is not what it should be"
[[ "$(in_vm 'systemctl is-enabled ptl-nat-guard.service ptl-nat-guard.timer | paste -sd" "')" == "enabled enabled" ]] \
  && ok "the guard and its timer start with the VM" || bad "the guard or its timer is not enabled"

in_vm 'networkctl reconfigure vlab0; networkctl reload; sleep 4'
[[ "$(blackholes)" == "$n" ]] && ok "networkd configures the NIC again: the routes stay" \
  || bad "networkd configured the NIC again and $(( n - $(blackholes) )) of $n routes are gone"
in_vm 'systemctl restart systemd-networkd; sleep 4'
[[ "$(blackholes)" == "$n" ]] && ok "networkd is restarted: the routes stay" || bad "networkd was restarted and the routes are gone"
[[ "$(in_vm 'bash /root/isolate.sh' 2>&1 | grep -c 'systemd-networkd keeps')" == 0 ]] \
  && ok "run again: networkd is not restarted a second time" || bad "a second run restarted networkd again"

# Something else removes two routes: the timer brings them back.
left=$(in_vm 'ip -4 route show type blackhole | head -2 | while read -r _ net _; do ip route del blackhole "$net"; done; ip -4 route show type blackhole | wc -l')
[[ "$left" == "$(( n - 2 ))" ]] || bad "the test could not remove two routes"
wait_for "$n" blackholes && ok "two routes removed by hand: the timer put them back" || bad "two routes removed by hand never came back"
said=$(in_vm 'journalctl -u ptl-nat-guard.service --no-pager -o cat')
grep -q '2 of .* routes were missing' <<<"$said" && ! grep -Eq 'Starting|Finished|Deactivated' <<<"$said" \
  && ok "... and the journal has one line about it, not one per minute" \
  || { bad "the journal of the guard is not what it should be"; echo "$said" | tail -6 | sed 's/^/       /'; }

# ------------------------------------------------------------------------------------
echo "Lab routes through GW01 (role lab_routing)"
# A lab built before this fix: the unit stayed "active" for ever, so its timer never started
# it again. The role must take such a lab off it.
in_vm 'printf "[Service]\nType=oneshot\nRemainAfterExit=yes\nExecStart=/bin/true\n[Install]\nWantedBy=multi-user.target\n" > /etc/systemd/system/ptl-lab-routes.service
       printf "[Timer]\nOnBootSec=3min\nOnUnitActiveSec=3min\nPersistent=true\nUnit=ptl-lab-routes.service\n[Install]\nWantedBy=timers.target\n" > /etc/systemd/system/ptl-lab-routes.timer
       systemctl daemon-reload; systemctl enable -q --now ptl-lab-routes.service ptl-lab-routes.timer'
[[ "$(in_vm 'systemctl is-active ptl-lab-routes.service')" == active ]] || bad "the test could not set up the old unit"
since=$(in_vm 'sleep 1; date "+%Y-%m-%d %H:%M:%S"')      # what the old unit logged does not count below

cat > "$T/play.yml" <<Y
- hosts: all
  gather_facts: false
  vars:
    lab_gateway: "$GW"
    lab_routes: [$(printf '"%s", ' $NETS)]
  roles: [lab_routing]
Y
export ANSIBLE_ROLES_PATH="$ROOT/ansible/deploy/roles" ANSIBLE_DEPRECATION_WARNINGS=False ANSIBLE_NOCOLOR=1
role() { (cd "$T" && ansible-playbook -i "$NAME," -c community.docker.docker -e ansible_python_interpreter=/usr/bin/python3 play.yml > "$T/play.log" 2>&1); }
role || { bad "the role did not apply"; tail -25 "$T/play.log" | sed 's/^/       /'; }
[[ "$(lab_routes)" == 4 ]] && ok "the role leaves the four routes in place" || bad "after the role there are $(lab_routes) of 4 routes"
[[ "$(in_vm "ip -4 route show proto static | grep -c 'via $GW'")" == 4 ]] \
  && ok "... and they are systemd-networkd's own (proto static)" || bad "the routes are not networkd's own"
[[ "$(in_vm 'systemctl is-active ptl-lab-routes.service')" == inactive ]] \
  && ok "a lab built before: its unit no longer stays active" || bad "the old unit is still active: the timer cannot start it again"
role && grep -Eq 'changed=0 +unreachable=0 +failed=0' "$T/play.log" && ok "applied again: nothing changes" \
  || { bad "a second run of the role changed something or failed"; grep -E 'changed:|fatal:|changed=' "$T/play.log" | sed 's/^/       /'; }

# Layer 1 alone (timer and script out of the way): networkd configures the NIC again, as
# Vagrant makes it do at every start, and puts the routes back itself.
in_vm 'systemctl stop ptl-lab-routes.timer; networkctl reconfigure vlab0; sleep 3'
[[ "$(lab_routes)" == 4 ]] && ok "networkd configures the lab NIC again: it puts the routes back itself" \
  || bad "networkd configured the lab NIC again and left $(lab_routes) of 4 routes"
in_vm 'systemctl start ptl-lab-routes.timer'

# Layers 2 and 3 alone (no drop-in, as on a VM where the lab NIC's unit was not found): the
# same reconfiguration loses every route, and the timer has to bring them back. Twice: the
# old timer ran once and never again. The timer waits until the loss has been seen: it runs
# every minute, and a run in those seconds would put the routes back before the check.
in_vm 'systemctl stop ptl-lab-routes.timer; rm -rf /etc/systemd/network/*.network.d; networkctl reload; sleep 3; networkctl reconfigure vlab0; sleep 2'
[[ "$(lab_routes)" == 0 ]] && ok "(the fault is real here: without networkd's help the routes are lost)" \
  || bad "the routes survived without networkd's help: the test no longer shows the fault"
in_vm 'systemctl start ptl-lab-routes.timer'
wait_for 4 lab_routes && ok "... and the timer put them back" || bad "the timer did not put the routes back"
in_vm 'ip route del 10.50.0.0/24; ip route del 10.10.10.0/24'
wait_for 4 lab_routes && ok "... and again, a minute later, when two are removed by hand" || bad "the timer did not run a second time"
said=$(in_vm "journalctl -u ptl-lab-routes.service --since '$since' --no-pager -o cat")
grep -q 'were missing and are back: 10.10.10.0/24 10.50.0.0/24$' <<<"$said" && ! grep -Eq 'Starting|Finished|Deactivated' <<<"$said" \
  && ok "... and the journal says which, with no line for the runs that found nothing to do" \
  || { bad "the journal of the lab routes is not what it should be"; echo "$said" | tail -6 | sed 's/^/       /'; }

# A restart of the machine, with everything in place: both sets of routes are there.
role || bad "the role did not apply the third time"
docker restart "$NAME" >/dev/null; booted || bad "the container did not come back"
wait_for "$n" blackholes 20 || true
[[ "$(blackholes)" == "$n" && "$(lab_routes)" == 4 ]] && ok "after a restart of the machine: the isolation and the lab routes are back" \
  || bad "after a restart of the machine: $(blackholes) of $n isolation routes, $(lab_routes) of 4 lab routes"
in_vm 'networkctl reconfigure vlab0; sleep 3'
[[ "$(blackholes)" == "$n" && "$(lab_routes)" == 4 ]] && ok "... and they stay when networkd configures the NICs again" \
  || bad "after the restart, a reconfiguration left $(blackholes) of $n isolation routes and $(lab_routes) of 4 lab routes"

(( fails )) && { echo "$fails checks FAILED"; exit 1; }
echo "routes: all checks passed"

#!/usr/bin/env bash
# lab.sh repeats `vagrant up/provision` (at most twice) when a run stopped on something
# temporary, and never when a task really failed. And `up` carries on a lab whose first
# configuration did not finish, instead of leaving it to Vagrant, which would skip the
# VMs it already marked as provisioned. Uses a fake `vagrant` (no VMs).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/lab/tools" "$T/bin"
cp "$ROOT/lab.sh" "$T/lab/lab.sh"; cp "$ROOT/tools/diagnose.tsv" "$T/lab/tools/"
cat > "$T/bin/vagrant" <<'F'
#!/usr/bin/env bash
# MODE=transient-once | transient-always | reset-once | hard
n=$(( $(cat "$COUNT" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$COUNT"
case "$MODE" in
  transient-once)   if [ "$n" -eq 1 ]; then echo 'fatal: [dc01]: UNREACHABLE! => No route to host'; echo 'dc01 : ok=3 unreachable=1 failed=0'; exit 2; fi ;;
  transient-always) echo 'fatal: [dc01]: UNREACHABLE! => No route to host'; echo 'dc01 : ok=3 unreachable=1 failed=0'; exit 2 ;;
  reset-once)       if [ "$n" -eq 1 ]; then echo 'SSH connection was reset! This usually happens when the machine is'; exit 1; fi ;;
  hard)             echo 'fatal: [dc01]: FAILED! => {"msg": "boom"}'; echo 'dc01 : ok=3 unreachable=0 failed=1'; exit 2 ;;
esac
echo 'dc01 : ok=9 unreachable=0 failed=0'
F
chmod +x "$T/bin/vagrant"
fail=0
run() {  # run <mode> -> prints "<exit> <calls>"
  export COUNT="$T/count"; rm -f "$COUNT"; export MODE="$1"
  set +e; (cd "$T/lab" && PATH="$T/bin:$PATH" PTL_RETRY_PAUSE=0 bash lab.sh provision >/dev/null 2>&1); local rc=$?; set -e
  echo "$rc $(cat "$COUNT")"
}
expect() { if [ "$2" = "$3" ]; then echo "  ok   $1"; else echo "  FAIL $1 (got '$3', wanted '$2')"; fail=1; fi; }
expect "a temporary failure is repeated once and then succeeds (exit 0, 2 calls)" "0 2" "$(run transient-once)"
expect "a persistent temporary failure stops after 2 repeats (exit 1, 3 calls)" "1 3" "$(run transient-always)"
expect "a VM that dropped its SSH session gets another try (exit 0, 2 calls)" "0 2" "$(run reset-once)"
expect "a real task failure is NOT repeated (exit 1, 1 call)" "1 1" "$(run hard)"

echo "== up carries on where the configuration stopped =="
lib() { (cd "$T/lab" && PTL_LAB_SH_LIB=1 bash -c "source ./lab.sh; $1" 2>&1); }
mark="$T/lab/.vagrant/ptl/configured"
rm -rf "$T/lab/.vagrant"
expect "a lab that has not finished its configuration: up configures again the VMs that exist" "vagrant up --provision" "$(lib up_command)"
run hard >/dev/null
expect "a configuration that failed leaves it that way" "no vagrant up --provision" "$([ -f "$mark" ] && echo yes || echo no) $(lib up_command)"
run transient-once >/dev/null
expect "a configuration that finished is written down, with its profile" "lite" "$(cat "$mark" 2>/dev/null)"
expect "... and from then on up only starts the lab" "vagrant up" "$(lib up_command)"
expect "... but another profile still has to be configured" "vagrant up --provision" "$(PROFILE=extended lib up_command)"
export COUNT="$T/count" MODE=ok
(cd "$T/lab" && PATH="$T/bin:$PATH" bash lab.sh destroy <<<"delete" >/dev/null 2>&1)
expect "destroy forgets it: the next lab is configured from the start" "no vagrant up --provision" "$([ -f "$mark" ] && echo yes || echo no) $(lib up_command)"

echo "== what the wrapper says when a run stops =="
say() { lib "diagnose '$1' ${2:-}" | sed 's/\x1b\[[0-9;]*m//g'; }
printf '==> web01: Running provisioner: lab-ip (shell)...\nThe provider for this Vagrant-managed machine is reporting that it\nis not yet ready for SSH. Depending on your provider this can carry\n' > "$T/ssh.log"
expect "a VM whose address Vagrant cannot find is explained" 1 "$(say "$T/ssh.log" failed | grep -c 'could not find the address of a VM')"
expect "commands in the advice are spelled for this wrapper, and the word lab is left alone" "1 1" \
  "$(say "$T/ssh.log" failed | grep -c -- '-> \./lab\.sh status\|: \./lab\.sh status') $(say "$T/ssh.log" failed | grep -c 'and the lab works around it')"
printf '==> web01: Running provisioner: lab-ip (shell)...\nSSH connection was reset! This usually happens when the machine is\ntaking too long to reboot.\n' > "$T/reset.log"
expect "a VM that stopped answering over SSH is explained, with what to do if it is damaged" "1 1" \
  "$(say "$T/reset.log" failed | grep -c 'stopped answering over SSH') $(say "$T/reset.log" failed | grep -c 'vagrant destroy -f <vm>, then \./lab\.sh up')"
printf 'something this tool has never seen\nlast line of the run\n' > "$T/odd.log"
expect "a failure it does not know shows the end of the run, not 'no errors'" "1 0" \
  "$(say "$T/odd.log" failed | grep -c 'last line of the run') $(say "$T/odd.log" failed | grep -c 'No errors found')"
expect "asked by hand about a clean log, it still says there are none" 1 "$(say "$T/odd.log" | grep -c 'No errors found')"

[ "$fail" -eq 0 ] && echo "wrapper retry: all checks passed"
exit "$fail"

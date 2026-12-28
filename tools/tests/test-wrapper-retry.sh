#!/usr/bin/env bash
# lab.sh repeats `vagrant up/provision` (at most twice) when a run stopped on something
# temporary, and never when a task really failed. Uses a fake `vagrant` (no VMs).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/lab/tools" "$T/bin"
cp "$ROOT/lab.sh" "$T/lab/lab.sh"; cp "$ROOT/tools/diagnose.tsv" "$T/lab/tools/"
cat > "$T/bin/vagrant" <<'F'
#!/usr/bin/env bash
# MODE=transient-once | transient-always | hard
n=$(( $(cat "$COUNT" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$COUNT"
case "$MODE" in
  transient-once)   if [ "$n" -eq 1 ]; then echo 'fatal: [dc01]: UNREACHABLE! => No route to host'; echo 'dc01 : ok=3 unreachable=1 failed=0'; exit 2; fi ;;
  transient-always) echo 'fatal: [dc01]: UNREACHABLE! => No route to host'; echo 'dc01 : ok=3 unreachable=1 failed=0'; exit 2 ;;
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
expect "a real task failure is NOT repeated (exit 1, 1 call)" "1 1" "$(run hard)"
[ "$fail" -eq 0 ] && echo "wrapper retry: all checks passed"
exit "$fail"

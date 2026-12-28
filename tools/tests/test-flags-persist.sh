#!/usr/bin/env bash
# The `flags` role must hand out the SAME flags on every run of a lab, or re-applying
# a single play (say `--limit gw01`) gives the scoreboard a new set while WEB01 and the
# Windows hosts keep the old one and no planted flag validates any more.
# Runs the real role on two local fake hosts; needs ansible-core + community.general.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/ansible/vulns" "$T/state"
cp -r "$ROOT/ansible/vulns/roles" "$T/ansible/vulns/"
cat > "$T/ansible/vulns/pb.yml" <<PB
- hosts: all
  gather_facts: false
  vars: {ptl_secret_dir: "$T/state"}
  roles: [flags]
PB
printf 'a ansible_connection=local\nb ansible_connection=local\n' > "$T/inv.ini"
export ANSIBLE_ROLES_PATH="$T/ansible/vulns/roles" ANSIBLE_HOST_KEY_CHECKING=False
export ANSIBLE_DEPRECATION_WARNINGS=False ANSIBLE_LOCALHOST_WARNING=False ANSIBLE_INVENTORY_UNPARSED_WARNING=False
run() { (cd "$T/ansible/vulns" && ansible-playbook -i "$T/inv.ini" pb.yml "$@" >"$T/out.log" 2>&1) || { cat "$T/out.log"; return 1; }; }
count() { python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1]))))' "$1"; }
fail=0
ok()  { printf '  ok   %s\n' "$1"; }
bad() { printf '  FAIL %s\n' "$1"; fail=1; }

run;                                   F="$T/state/flags.json"; cp "$F" "$T/first.json"
[[ "$(count "$F")" == 13 ]] && ok "first run writes 13 flags to flags.json" || bad "first run did not write 13 flags"
cp "$T/soluciones/flags.txt" "$T/first.txt"
run;                                   cmp -s "$T/first.json" "$F" && ok "second run keeps the same flags"          || bad "second run changed the flags"
cmp -s "$T/first.txt" "$T/soluciones/flags.txt" && ok "soluciones/flags.txt is byte-identical between runs"  || bad "soluciones/flags.txt changed between runs"
run --limit a;                         cmp -s "$T/first.json" "$F" && ok "a run limited to one host keeps the flags" || bad "a run limited to one host changed the flags"
run -e profile=ampliado
if [[ "$(count "$F")" == 17 ]] && python3 - "$T/first.json" "$F" <<'PY'
import json, sys
a, b = (json.load(open(p)) for p in sys.argv[1:3])
sys.exit(0 if all(b[k] == v for k, v in a.items()) else 1)
PY
then ok "the extended profile adds 4 flags and keeps the original 13"; else bad "the extended profile changed or lost flags"; fi
rm -f "$F"; run;                       cmp -s "$T/first.json" "$F" && bad "a lab without saved flags reused old ones" || ok "a lab without flags.json gets a fresh set"
[[ $fail -eq 0 ]] && echo "flags persistence: all checks passed" || { echo "flags persistence: FAILED"; exit 1; }

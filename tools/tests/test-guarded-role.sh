#!/usr/bin/env bash
# Test of ansible/vulns/guarded_role.yml + summary.yml with toy roles (no VMs):
#   - a failing weakness role is rescued and the run continues with the next role;
#   - later plays still run on the host whose role failed;
#   - summary.yml fails the run at the very end and lists what was not planted;
#   - a clean host is untouched.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/roles/okrole/tasks" "$T/roles/badrole/tasks"
cat > "$T/roles/okrole/tasks/main.yml" <<'Y'
- ansible.builtin.debug: { msg: "ok role runs on {{ inventory_hostname }}" }
Y
cat > "$T/roles/badrole/tasks/main.yml" <<'Y'
- ansible.builtin.fail: { msg: "boom" }
  no_log: true
Y
printf '[defaults]\n' > "$T/ansible.cfg"
printf 'h1 ansible_connection=local\nh2 ansible_connection=local\n' > "$T/inv"
cat > "$T/play.yml" <<Y
- hosts: all
  gather_facts: false
  tasks:
    - ansible.builtin.include_tasks: $ROOT/ansible/vulns/guarded_role.yml
      loop: [okrole, badrole, okrole]
      loop_control: { loop_var: ptl_role }
      when: inventory_hostname == 'h1' or ptl_role != 'badrole'
- hosts: all
  gather_facts: false
  tasks:
    - ansible.builtin.debug: { msg: "LATER-PLAY-RAN {{ inventory_hostname }}" }
- import_playbook: $ROOT/ansible/vulns/summary.yml
Y
set +e
OUT="$(ANSIBLE_ROLES_PATH="$T/roles" ANSIBLE_NOCOLOR=1 ANSIBLE_CONFIG="$T/ansible.cfg" ansible-playbook -i "$T/inv" "$T/play.yml" 2>&1)"
RC=$?
set -e
fail=0
check() { if echo "$OUT" | grep -qE "$2"; then echo "  ok   $1"; else echo "  FAIL $1"; fail=1; fi; }
if [ "$RC" -ne 0 ]; then echo "  ok   the run fails at the end"; else echo "  FAIL the run should fail at the end"; fail=1; fi
check "later play ran on the failing host" 'LATER-PLAY-RAN h1'
check "the role after the failing one still ran" 'ok role runs on h1'
check "summary names the missing weakness" 'badrole on h1'
check "h1 rescued=1, failed=1 (the summary)" 'h1 +: ok=[0-9]+ +changed=[0-9]+ +unreachable=0 +failed=1 +skipped=[0-9]+ +rescued=1'
check "h2 is clean" 'h2 +: ok=[0-9]+ +changed=[0-9]+ +unreachable=0 +failed=0 +skipped=[0-9]+ +rescued=0'
if [ "$fail" -eq 0 ]; then echo "guarded_role: all checks passed"; else echo "$OUT" | tail -40; exit 1; fi

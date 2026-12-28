#!/usr/bin/env bash
# Every VM image is on disk before the first VM is created.
#
# Vagrant fetches a VM's image right before it creates that VM, so the second and third
# images (10 GB each) would arrive while the first VMs are running; on a slow disk that
# starves them of I/O long enough to break them. The Vagrantfile fetches all of them first.
#
# Real Vagrant, the lab's own Vagrantfile, a registry made of local files with an image
# that is only its label, and a VBoxManage that writes down what it is asked and how many
# images there were at that moment. No VM is created.   VAGRANT=<path> picks the binary.
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
VAGRANT=${VAGRANT:-vagrant}
command -v "$VAGRANT" >/dev/null || { echo "boxes first: Vagrant is not installed"; exit 1; }

mkdir -p "$T/lab/tools" "$T/lab/ansible/deploy/inventory" "$T/registry" "$T/box" "$T/bin"
cp "$ROOT/tools/ptl-vmware-lease.rb" "$T/lab/tools/"
# The lab's Vagrantfile, pointed at the local registry instead of the real one.
sed "s#https://registry.vagrant.gusztavvargadr.me/api/v2/vagrant/gusztavvargadr/#file://$T/registry/#" \
  "$ROOT/Vagrantfile" > "$T/lab/Vagrantfile"
grep -q "file://$T/registry/windows-10" "$T/lab/Vagrantfile" || { echo "boxes first: the registry address in the Vagrantfile changed"; exit 1; }

printf '{"provider":"virtualbox"}' > "$T/box/metadata.json"; : > "$T/box/box.ovf"
tar -C "$T/box" -cf "$T/registry/label-only.box" metadata.json box.ovf
for box in ubuntu-server windows-server windows-10; do
  printf '{"name":"gusztavvargadr/%s","versions":[{"version":"2612.0.0","providers":[{"name":"virtualbox","url":"file://%s/registry/label-only.box"}]}]}' \
    "$box" "$T" > "$T/registry/$box"
done

cat > "$T/bin/VBoxManage" <<'S'
#!/bin/sh
echo "$(ls "$VAGRANT_HOME/boxes" 2>/dev/null | wc -l) images | $*" >> "$PTL_CALLS"
case "$1" in
  --version) echo "7.1.6r167084" ;;
  list) exit 0 ;;
  *) echo "VBoxManage: this is a test double, it creates nothing" >&2; exit 1 ;;
esac
S
chmod +x "$T/bin/VBoxManage"

fails=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; fails=$((fails+1)); }
# up <home> [machine...]: `vagrant up` until VirtualBox is asked to create the first VM.
LAB="$T/lab"
up() {
  local home=$1; shift; : > "$T/calls"
  (cd "$LAB" && rm -rf .vagrant && env -u PTL_PROVIDER -u PROFILE -u PTL_BOX_LATEST PATH="$T/bin:$PATH" \
     VAGRANT_HOME="$T/$home" PTL_CALLS="$T/calls" PTL_LINUX_BOX=gusztavvargadr PTL_HYPERV=0 \
     VAGRANT_CHECKPOINT_DISABLE=1 "$VAGRANT" up "$@" > "$T/out" 2>&1)
}
# The line VBoxManage wrote when it was asked for the first VM.
first_vm() { grep -m1 '| import ' "$T/calls" || echo "no VM was asked for"; }

up home1
[[ "$(first_vm)" == "3 images | import "* ]] \
  && ok "the whole lab: the three images are there before the first VM" \
  || { bad "the whole lab: when the first VM was created there were: $(first_vm)"; sed 's/^/       /' "$T/out" | tail -15; }
grep -q "Tenant 0 fetches every VM image before the first VM starts" "$T/out" \
  && ok "... and the screen says so" || bad "... but the screen does not say so"
for box in ubuntu-server windows-server windows-10; do
  [[ -d "$T/home1/boxes/gusztavvargadr-VAGRANTSLASH-$box/2612.0.0" ]] || bad "$box is missing"
done

up home1
[[ "$(first_vm)" == "3 images | import "* ]] && ! grep -q "Running trigger" "$T/out" \
  && ok "nothing to fetch: nothing is said" || bad "nothing to fetch, and yet: $(grep -m1 'Running trigger' "$T/out")"

up home2 web01
[[ "$(first_vm)" == "1 images | import "* ]] && ! grep -q "Running trigger" "$T/out" \
  && ok "one VM asked for by name: only its image" \
  || bad "one VM asked for by name: when it was created there were: $(first_vm)"

# The step itself breaks (here: a Vagrant without the piece it uses). The lab is built the
# way it was before, each image when its VM is created, and the screen says why.
mkdir -p "$T/lab2/tools" "$T/lab2/ansible/deploy/inventory"; cp "$T/lab/tools/"* "$T/lab2/tools/"
sed 's/Vagrant::Action::Builtin::HandleBox }/Vagrant::Action::Builtin::NoSuchStep }/' "$T/lab/Vagrantfile" > "$T/lab2/Vagrantfile"
cmp -s "$T/lab/Vagrantfile" "$T/lab2/Vagrantfile" && bad "the test could not break the step (the Vagrantfile changed)"
LAB="$T/lab2"; up home3; LAB="$T/lab"
[[ "$(first_vm)" == "1 images | import "* ]] && grep -q "could not be fetched first (NameError" "$T/out" \
  && ok "the step itself breaks: the lab is built as before, and the screen says why" \
  || { bad "the step itself breaks: $(first_vm)"; sed 's/^/       /' "$T/out" | tail -15; }

# An image that cannot be downloaded: the build stops there, before any VM exists.
sed -i "s#file://$T/registry/label-only.box#file://$T/registry/not-there.box#" "$T/registry/windows-10"
up home4
[[ "$(first_vm)" == "no VM was asked for" ]] && ! grep -q "could not be fetched first" "$T/out" \
  && [[ -d "$T/home4/boxes/gusztavvargadr-VAGRANTSLASH-windows-server" ]] \
  && ok "an image that cannot be downloaded: it stops before any VM is created" \
  || { bad "an image that cannot be downloaded: $(first_vm)"; sed 's/^/       /' "$T/out" | tail -15; }

(( fails )) && { echo "$fails checks FAILED"; exit 1; }
echo "boxes first: all checks passed"

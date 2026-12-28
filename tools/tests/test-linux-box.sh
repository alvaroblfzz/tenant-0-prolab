#!/usr/bin/env bash
# Which Ubuntu box the Vagrantfile picks: bento while Vagrant Cloud exists (it closes on
# 31 December 2026) or where it is already downloaded, and gusztavvargadr's otherwise.
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir "$T/lab"; cp "$ROOT/Vagrantfile" "$T/lab/"; mkdir -p "$T/lab/ansible/deploy/inventory" "$T/lab/tools"
cp "$ROOT/tools/ptl-vmware-lease.rb" "$T/lab/tools/"   # the Vagrantfile loads it on VMware
cat > "$T/stub.rb" <<'R'
module Vagrant; def self.configure(_) = nil; end
today = Time.utc(*ENV["TODAY"].split("-").map(&:to_i))
Time.define_singleton_method(:now) { today }
load File.join(ARGV[0], "Vagrantfile")
puts [BOX_LINUX, BOX_VERSIONS[BOX_LINUX], BOX_URL[BOX_LINUX] ? "own registry" : "default registry"].join(" | ")
R
fails=0
pick() { # pick <label> <expected> <date> [VAR=value...]
  local got; got=$(env -u PTL_LINUX_BOX -u VAGRANT_DEFAULT_PROVIDER -u PTL_PROVIDER PTL_HYPERV=0 VAGRANT_HOME="$T/home" TODAY="$3" "${@:4}" ruby "$T/stub.rb" "$T/lab" 2>&1)
  if [[ "$got" == "$2" ]]; then echo "  ok   $1"; else echo "  FAIL $1: $got"; fails=$((fails+1)); fi
}
box() { mkdir -p "$T/home/boxes/bento-VAGRANTSLASH-ubuntu-24.04/$1"; echo '{}' > "$T/home/boxes/bento-VAGRANTSLASH-ubuntu-24.04/$1/metadata.json"; }
BENTO="bento/ubuntu-24.04 | >= 202510.26.0 | default registry"
OTHER="gusztavvargadr/ubuntu-server | >= 2611.0.0 | own registry"

pick "until 30 December: bento" "$BENTO" 2026-12-30
pick "from 31 December: the other one" "$OTHER" 2026-12-31
pick "chosen by hand before" "$OTHER" 2026-12-01 PTL_LINUX_BOX=gusztavvargadr
pick "chosen by hand after" "$BENTO" 2027-06-01 PTL_LINUX_BOX=bento
box 202508.03.0/amd64/virtualbox
pick "a downloaded bento that is too old does not count" "$OTHER" 2027-01-01
box 202510.26.0/amd64/vmware_desktop
pick "nor does one for another hypervisor" "$OTHER" 2027-01-01
pick "... but it does on that one" "$BENTO" 2027-01-01 VAGRANT_DEFAULT_PROVIDER=vmware_desktop PTL_PROVIDER=vmware
box 202510.26.0/amd64/virtualbox
pick "a downloaded bento is still used" "$BENTO" 2027-01-01
rm -rf "$T/home"; box 202510.26.0/virtualbox
pick "... in the older folder layout too" "$BENTO" 2027-01-01

(( fails )) && { echo "$fails checks FAILED"; exit 1; }
echo "linux box: all checks passed"

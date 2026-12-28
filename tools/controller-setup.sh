#!/usr/bin/env bash
# =============================================================================
# Runs INSIDE GW01 (Vagrant shell provisioner, as root). Turns GW01 into the lab's
# Ansible controller, so the host computer never needs Ansible:
#   1. Ansible + pywinrm in an isolated venv. It is one pinned release of the
#      "ansible" package from PyPI (ansible/requirements.txt), which brings the
#      collections the playbooks use. Nothing is downloaded from Ansible Galaxy.
#   2. a check that those collections are the ones ansible/requirements.yml asks for
#   3. the per-VM SSH keys Vagrant generated, with safe permissions
# Safe to run again: it skips what is already in place.
# =============================================================================
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
VENV=/opt/ptl-ansible
PIP_REQS=/vagrant/ansible/requirements.txt
# The release to install, as requirements.txt pins it: "ansible==13.8.0".
PIN=$(tr -d '\r' < "$PIP_REQS" | grep -E '^ansible==[0-9]+(\.[0-9]+)+$') || {
  echo "[controller] ansible/requirements.txt must pin the ansible package, as in ansible==13.8.0" >&2
  exit 1
}

have=$("$VENV/bin/python" -c 'from importlib.metadata import version; print("ansible==" + version("ansible"))' 2>/dev/null || true)
if [ "$have" != "$PIN" ]; then
  echo "[controller] Installing Ansible inside GW01 (one-time, ~3 min)"
  for i in 1 2 3; do apt-get update -qq && break || sleep 10; done
  apt-get install -y -qq python3-venv python3-apt >/dev/null
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install -q --upgrade pip
  # One large download (about 55 MB). Ask again if the connection drops half way.
  for try in 1 2 3; do
    "$VENV/bin/pip" install -q -r "$PIP_REQS" && break
    if [ "$try" = 3 ]; then
      echo "[controller] PyPI did not deliver Ansible. Run the same command again in a few minutes." >&2
      exit 1
    fi
    echo "[controller] The download of Ansible stopped (try $try of 3); trying again"
    sleep 10
  done
fi
# Put the venv's commands on PATH. Small wrappers (not symlinks) so they can hide
# harmless noise (a library's "DSA is deprecated", Vagrant's "--inventory-file is
# deprecated") that looks like an error to someone new to Ansible.
for bin in "$VENV"/bin/ansible*; do
  dst="/usr/local/bin/$(basename "$bin")"
  rm -f "$dst"
  printf '#!/bin/sh\nPYTHONWARNINGS="ignore:DSA is deprecated" ANSIBLE_DEPRECATION_WARNINGS=False exec %s "$@"\n' "$bin" > "$dst"
  chmod 755 "$dst"
done
echo "[controller] $(ansible --version | head -1)"

echo "[controller] Ansible collections (they come inside the ansible package)"
# A lab set up with an earlier version of this script downloaded its collections
# from Ansible Galaxy into the vagrant user's home, which is where Ansible looks
# first. Set that copy aside, so the playbooks run with the pinned ones. Nothing
# is deleted.
GALAXY_COPY=/home/vagrant/.ansible/collections
if [ -d "$GALAXY_COPY/ansible_collections" ]; then
  aside="$GALAXY_COPY.from-galaxy"
  if [ -e "$aside" ]; then aside="$aside.$(date +%Y%m%d%H%M%S)"; fi
  mv "$GALAXY_COPY" "$aside"
  echo "[controller]   an earlier setup downloaded them from Ansible Galaxy: that copy is now in $aside and is no longer used"
fi
"$VENV/bin/python" /vagrant/tools/controller-collections.py /vagrant/ansible/requirements.yml | sed 's/^/[controller]   /'

echo "[controller] SSH keys for the lab VMs"
install -d -o vagrant -g vagrant -m 700 /home/vagrant/.ssh/ptl
for key in /vagrant/.vagrant/machines/*/{virtualbox,vmware_desktop}/private_key; do
  [ -f "$key" ] || continue
  name=$(basename "$(dirname "$(dirname "$key")")")
  install -o vagrant -g vagrant -m 600 "$key" "/home/vagrant/.ssh/ptl/$name"
done
ls /home/vagrant/.ssh/ptl | sed 's/^/[controller]   key: /'
echo "[controller] Ready"

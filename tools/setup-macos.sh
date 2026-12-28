#!/usr/bin/env bash
# =============================================================================
# Tenant 0 — macOS setup (Intel Macs only). Installs VirtualBox and Vagrant with
# Homebrew. Ansible runs inside the lab. Normally: ./lab.sh setup
# =============================================================================
set -euo pipefail
echo; echo "== Tenant 0 — macOS setup =="
[[ "$(uname -m)" == "x86_64" ]] || { echo "✘ Apple Silicon Macs can't run this lab: its Windows VMs are x86-64. Use an Intel/AMD computer."; exit 1; }
command -v brew >/dev/null || { echo "✘ Homebrew is required: install it from https://brew.sh and run this again."; exit 1; }
command -v VBoxManage >/dev/null || brew install --cask virtualbox
command -v vagrant >/dev/null || { brew tap hashicorp/tap; brew install hashicorp/tap/hashicorp-vagrant; }
echo "  ✔ VirtualBox $(VBoxManage --version 2>/dev/null || echo '(allow the Oracle extension in System Settings → Privacy & Security, then reboot)')"
echo "  ✔ $(vagrant --version)"
echo; echo "  Next step:  ./lab.sh up"

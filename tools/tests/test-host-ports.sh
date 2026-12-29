#!/usr/bin/env bash
# On VirtualBox, nothing of the lab listens on the addresses of the computer that other
# machines can reach.
#
# A forwarded port with no host address is opened on every address of the computer, the
# one on the home or office network included. Vagrant's own (SSH, WinRM) are on 127.0.0.1,
# and so are the lab's. The Windows images bring one more in their own Vagrantfile, the
# remote desktop (3389 -> 53389), with no address: the lab turns it off.
#
# Real Vagrant, the lab's own Vagrantfile, a registry made of local files with images that
# are only their label and the Vagrantfile the real ones carry, and a VBoxManage that
# creates nothing. No VM is created.   VAGRANT=<path> picks the binary.
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
VAGRANT=${VAGRANT:-vagrant}
command -v "$VAGRANT" >/dev/null || { echo "host ports: Vagrant is not installed"; exit 1; }

mkdir -p "$T/lab/tools" "$T/lab/ansible/deploy/inventory" "$T/registry" "$T/linux" "$T/windows" "$T/bin"
cp "$ROOT/tools/ptl-vmware-lease.rb" "$T/lab/tools/"
# The lab's Vagrantfile, pointed at the local registry, and with one more block at the end:
# before a VM is created, write down the ports Vagrant is going to forward for it.
sed "s#https://registry.vagrant.gusztavvargadr.me/api/v2/vagrant/gusztavvargadr/#file://$T/registry/#" \
  "$ROOT/Vagrantfile" > "$T/lab/Vagrantfile"
grep -q "file://$T/registry/windows-10" "$T/lab/Vagrantfile" || { echo "host ports: the registry address in the Vagrantfile changed"; exit 1; }
cat >> "$T/lab/Vagrantfile" <<'R'

Vagrant.configure("2") do |config|
  config.trigger.before :up do |t|
    t.name = "test: forwarded ports"
    t.ruby do |_env, machine|
      File.open(ENV.fetch("PTL_PORTS"), "a") do |f|
        machine.config.vm.networks.each do |type, o|
          next unless type == :forwarded_port && !o[:disabled]
          f.puts "#{machine.name} #{o[:id]} guest=#{o[:guest]} on=#{o[:host_ip].to_s.empty? ? 'every-address' : o[:host_ip]}"
        end
      end
    end
  end
end
R

# What the images carry (github.com/gusztavvargadr/packer, src/windows/vagrant/virtualbox.Vagrantfile
# with its default ports = "3389"; the Ubuntu one has no ports).
cat > "$T/windows/Vagrantfile" <<'R'
Vagrant.configure(2) do |config|
  config.vm.guest = :windows
  config.vm.communicator = 'winrm'
  config.winssh.shell = 'powershell'

  config.vm.provider 'virtualbox' do |provider, override|
    provider.cpus = 2
    provider.memory = 2048

    override.vm.network :forwarded_port, guest: 3389, host: 53389, auto_correct: true
  end
end
R
cat > "$T/linux/Vagrantfile" <<'R'
Vagrant.configure(2) do |config|
  config.vm.provider 'virtualbox' do |provider, override|
    provider.cpus = 2
    provider.memory = 2048

  end
end
R
for kind in linux windows; do
  printf '{"provider":"virtualbox"}' > "$T/$kind/metadata.json"; : > "$T/$kind/box.ovf"
  tar -C "$T/$kind" -cf "$T/registry/$kind.box" metadata.json box.ovf Vagrantfile
done
for pair in ubuntu-server:linux windows-server:windows windows-10:windows; do
  printf '{"name":"gusztavvargadr/%s","versions":[{"version":"2612.0.0","providers":[{"name":"virtualbox","url":"file://%s/registry/%s.box"}]}]}' \
    "${pair%%:*}" "$T" "${pair##*:}" > "$T/registry/${pair%%:*}"
done

cat > "$T/bin/VBoxManage" <<'S'
#!/bin/sh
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
# up [machine...]: `vagrant up` until VirtualBox is asked to create a VM (it refuses).
up() {
  (cd "$T/lab" && rm -rf .vagrant && env -u PTL_PROVIDER -u PTL_BOX_LATEST PATH="$T/bin:$PATH" \
     VAGRANT_HOME="$T/home" PTL_PORTS="$T/ports" PTL_LINUX_BOX=gusztavvargadr PTL_HYPERV=0 PROFILE=extended \
     VAGRANT_CHECKPOINT_DISABLE=1 "$VAGRANT" up "$@" > "$T/out" 2>&1)
}

up                      # fetches the three images (the images' own settings count from then on)
: > "$T/ports"
vms="web01 dc01 ws01 fs01 dc02 ws02 mssql01 bkp01 gw01"
for vm in $vms; do up "$vm"; done

n=$(awk '{print $1}' "$T/ports" | sort -u | wc -l | tr -d ' ')
[[ "$n" == 9 ]] && ok "the ports of the nine machines of the extended profile were read" \
  || { bad "ports were read for $n machines, not 9"; sed 's/^/       /' "$T/out" | tail -15; }
grep -q '^dc01 winrm guest=5985 on=127.0.0.1$' "$T/ports" && grep -q '^web01 ssh guest=22 on=127.0.0.1$' "$T/ports" \
  && ok "Vagrant's own (SSH, WinRM) are on 127.0.0.1" \
  || { bad "Vagrant's own ports are not where they were expected:"; sed 's/^/       /' "$T/ports"; }
grep -q '^gw01 scoreboard guest=8090 on=127.0.0.1$' "$T/ports" \
  && ok "the scoreboard is on 127.0.0.1" || { bad "the scoreboard is not on 127.0.0.1:"; grep '^gw01' "$T/ports" | sed 's/^/       /'; }
open=$(grep -v ' on=127\.0\.0\.1$' "$T/ports")
[[ -z "$open" ]] && ok "no port of any machine is opened on every address of the computer" \
  || { bad "ports opened beyond 127.0.0.1:"; sed 's/^/       /' <<<"$open"; }
grep -q 'guest=3389' "$T/ports" && bad "the remote desktop of a Windows VM is still forwarded" \
  || ok "the remote desktop forward the Windows images bring is off"

# The test itself: without the lab's line, the images' forward is seen (so the check above means something).
grep -v 'id: "tcp53389", disabled: true' "$T/lab/Vagrantfile" > "$T/lab/Vagrantfile.without" && mv "$T/lab/Vagrantfile.without" "$T/lab/Vagrantfile"
: > "$T/ports"; up dc01
grep -q '^dc01 tcp53389 guest=3389 on=every-address$' "$T/ports" \
  && ok "without the lab's line the test sees the images' forward, on every address" \
  || { bad "without the lab's line the test saw:"; sed 's/^/       /' "$T/ports"; }

(( fails )) && { echo "$fails checks FAILED"; exit 1; }
echo "host ports: all checks passed"

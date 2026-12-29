#!/usr/bin/env bash
# The lab runs on VirtualBox (default) or VMware Workstation. Without either of them (and
# without Vagrant) this checks what decides how each one is built:
#   1. the Vagrantfile, evaluated with a stub of Vagrant's DSL, for both hypervisors;
#   2. lab.sh: remembering the choice, and the edits to Kali's .vmx and VMware's files;
#   3. the address ranges that tools/ptl-linux-net.sh isolates on VMware's NAT network.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
expect() { if [ "$2" = "$3" ]; then echo "  ok   $1"; else printf '  FAIL %s\n       got:    %s\n       wanted: %s\n' "$1" "$3" "$2"; fail=1; fi; }

mkdir -p "$T/lab/ansible/deploy/inventory" "$T/lab/tools"
cp "$ROOT/Vagrantfile" "$ROOT/lab.sh" "$T/lab/"
cp "$ROOT/tools/ptl-vmware-lease.rb" "$T/lab/tools/"

echo "== Vagrantfile =="
cat > "$T/stub.rb" <<'R'
# Records what the Vagrantfile asks for; prints it as JSON.
require "json"
module Vagrant
  module Errors; class VagrantError < StandardError; end; end
  module Util; module Platform; def self.windows? = false; def self.wsl? = false; end; end
  class Rec
    attr_reader :set, :calls, :vmx, :subs
    def initialize = (@set, @calls, @vmx, @subs = {}, [], {}, {})
    def method_missing(name, *args, **kw, &blk)
      key = name.to_s
      return @set[key.chomp("=")] = args.first if key.end_with?("=")
      if blk && %w[define provider].include?(key)
        r = Rec.new
        # `override` (2nd argument of a provider block) only counts for the provider in use.
        used = name != :provider || args.first.to_s == ENV["VAGRANT_DEFAULT_PROVIDER"]
        blk.call(r, Struct.new(:vm).new(used ? self : Rec.new))
        @subs[args.first.to_s] = r; return r
      end
      return (@subs[key] ||= Rec.new) if args.empty? && kw.empty?
      @calls << [key, args, kw]; nil
    end
    def respond_to_missing?(*) = true
  end
  def self.configure(_) = (yield($cfg = Rec.new))
end
begin
  load File.join(ARGV[0], "Vagrantfile")
rescue Vagrant::Errors::VagrantError => e
  puts JSON.dump("error" => e.message); exit
end
out = $cfg.subs["vm"].subs.map do |name, node|
  vm = node.subs["vm"]
  kind, prov = vm.subs.find { |k, _| %w[virtualbox vmware_desktop].include?(k) && (k == ENV["VAGRANT_DEFAULT_PROVIDER"]) }
  nets = vm.calls.select { |c, a, _| c == "network" && a.first == "private_network" }.map { |_, _, kw| kw }
  lab = vm.calls.find { |c, a, _| c == "provision" && a.first == "lab-ip" }
  [name, { "provider" => kind, "set" => prov.set, "vmx" => prov.vmx,
           "nets" => nets, "lab_ip" => lab && lab[2][:args],
           "ports" => vm.calls.select { |c, a, _| c == "network" && a.first == "forwarded_port" }.map { |_, _, kw| kw },
           "folders" => vm.calls.select { |c, *_| c == "synced_folder" }.map { |_, _, kw| kw } }]
end.to_h
puts JSON.dump("provider" => ENV["VAGRANT_DEFAULT_PROVIDER"], "vms" => out,
               "lease_fallback" => defined?(PtlVmwareLease) ? "loaded" : "not loaded")
R
vf() { env -u PTL_PROVIDER -u VAGRANT_DEFAULT_PROVIDER PTL_HYPERV=0 "$@" ruby "$T/stub.rb" "$T/lab"; }
prov() { vf "$@" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("provider") or "error: "+d["error"].split(".")[0])'; }

expect "VirtualBox is the default" virtualbox "$(prov)"
expect "PTL_PROVIDER=vmware selects VMware" vmware_desktop "$(prov PTL_PROVIDER=vmware)"
expect "an unknown hypervisor is refused" "error: PTL_PROVIDER=qemu is not valid: use virtualbox or vmware" "$(prov PTL_PROVIDER=qemu)"

# On VMware, Vagrant loses a VM whose name has just changed (tools/ptl-vmware-lease.rb).
fallback() { vf "$@" | python3 -c 'import json, sys; print(json.load(sys.stdin)["lease_fallback"])'; }
expect "VMware: the Vagrantfile loads the lookup of a renamed VM's address" loaded "$(fallback PTL_PROVIDER=vmware)"
expect "VirtualBox: it does not" "not loaded" "$(fallback)"

# The bigger profile is asked for as "extended"; its older name, ampliado, still works.
names() { vf "$@" | python3 -c 'import json, sys; print(" ".join(json.load(sys.stdin)["vms"]))'; }
expect "the lite profile builds five machines" 5 "$(names | wc -w | tr -d ' ')"
expect "PROFILE=extended builds nine" 9 "$(names PROFILE=extended | wc -w | tr -d ' ')"
expect "PROFILE=ampliado still builds the same nine" "$(names PROFILE=extended)" "$(names PROFILE=ampliado)"

vf PROFILE=extended > "$T/vbox.json"
vf PROFILE=ampliado PTL_PROVIDER=vmware > "$T/vmware.json"
vf PROFILE=ampliado PTL_PROVIDER=vmware PTL_PREFIX=PTL2 > "$T/vmware2.json"
if python3 - "$T" <<'P'
import json, re, sys
load = lambda n: json.load(open(f"{sys.argv[1]}/{n}.json"))["vms"]
vb, vm, vm2 = load("vbox"), load("vmware"), load("vmware2")
bad = 0
def check(label, ok, detail=""):
    global bad
    print(f"  {'ok  ' if ok else 'FAIL'} {label}" + ("" if ok else f": {detail}"))
    bad += not ok
ZONE = {"10.50.0": "edge", "10.10.50": "dmz", "10.10.10": "servers", "10.10.20": "users", "10.10.40": "storage"}
zone = lambda ip: ZONE[ip.rsplit(".", 1)[0]]
check("both build the same nine machines", list(vb) == list(vm) and len(vb) == 9, f"{list(vb)} / {list(vm)}")
check("VirtualBox: every lab network is an internal network",
      all(n["virtualbox__intnet"] == "ptl_" + zone(n["ip"]) for v in vb.values() for n in v["nets"]))
check("VirtualBox: no VMware leftovers (Linux VMs keep Vagrant's own network setup)",
      all(v["provider"] == "virtualbox" for v in vb.values()) and vb["web01"]["lab_ip"] is None
      and vb["dc01"]["lab_ip"] == ["-LabIp", "10.10.10.10"])
check("VMware: no private_network (it would put the host inside every zone)", not any(v["nets"] for v in vm.values()))
def nics(v):
    n = {}
    for k, val in v["vmx"].items():
        m = re.fullmatch(r"ethernet(\d+)\.(\w+)", k)
        if m: n.setdefault(int(m[1]), {})[m[2]] = val
    return n
seg, macs = {}, []
for name, v in vb.items():
    n = nics(vm[name])
    check(f"VMware: {name} has the same lab networks, as LAN segments", len(n) == len(v["nets"])
          and all(x["connectiontype"] == "pvn" and x["present"] == "TRUE" for x in n.values()) and 0 not in n, n)
    for want, (i, x) in zip(v["nets"], sorted(n.items())):
        seg.setdefault(zone(want["ip"]), set()).add(x["pvnid"]); macs.append(x["address"])
        args = vm[name]["lab_ip"]
        pair = f'{x["address"]}={want["ip"]}/24' in args or (args[1] == want["ip"] and args[3] == x["address"])
        check(f"VMware: {name} gives {want['ip']} to the right adapter", pair, args)
        check(f"VMware: {name} adapter {i} comes after the NAT one on the PCI bus", int(x["pcislotnumber"]) == 256 + 1024 * (i - 1))
check("VMware: one ID per network, shared by all its VMs", all(len(s) == 1 for s in seg.values()) and len(set.union(*seg.values())) == 5, seg)
check("VMware: IDs have Workstation's format", all(re.fullmatch(r"52( [0-9a-f]{2}){7}-[0-9a-f]{2}( [0-9a-f]{2}){7}", i) for s in seg.values() for i in s))
check("VMware: MACs are unique and in VMware's static range", len(set(macs)) == len(macs)
      and all(re.fullmatch(r"00:50:56:[0-3][0-9a-f]:[0-9a-f]{2}:[0-9a-f]{2}", m) for m in macs), macs)
check("VMware: another prefix is another lab (no shared network)",
      not {x["pvnid"] for v in vm.values() for x in nics(v).values()} & {x["pvnid"] for v in vm2.values() for x in nics(v).values()})
check("VMware: every VM but GW01 is isolated on the shared NAT network",
      all(("-IsolateNat" in v["lab_ip"] or "--isolate-nat" in v["lab_ip"]) == (n != "gw01") for n, v in vm.items()))
check("VirtualBox: only the scoreboard is forwarded, to 127.0.0.1",
      [(n, p["host"], p["host_ip"]) for n, v in vb.items() for p in v["ports"] if not p.get("disabled")] == [("gw01", 8090, "127.0.0.1")])
WINDOWS = {"dc01", "ws01", "fs01", "dc02", "ws02", "mssql01", "bkp01"}
check("VirtualBox: the remote desktop forward the Windows images bring is turned off, on every Windows VM and only there",
      {n for n, v in vb.items() if [p for p in v["ports"] if p.get("disabled")] == [{"guest": 3389, "host": 53389, "id": "tcp53389", "disabled": True}]} == WINDOWS
      and not any(p.get("disabled") for n, v in vb.items() if n not in WINDOWS for p in v["ports"]))
check("VMware: no forwarded ports, not even the ones Vagrant and the boxes add",
      all({p["id"] for p in v["ports"] if p["disabled"]} == {"ssh", "winrm", "winrm-ssl", "tcp53389"} and len(v["ports"]) == 4 for v in vm.values()))
shared = lambda v: [f for f in v["folders"] if not f.get("disabled")]
check("only GW01 mounts the repository, on both", all(bool(shared(v)) == (n == "gw01") for d in (vb, vm) for n, v in d.items()))
sys.exit(bad > 0)
P
then :; else fail=1; fi

echo "== lab.sh =="
sh_lib() { (cd "$T/lab" && env -u PTL_PROVIDER PTL_LAB_SH_LIB=1 "${@:2}" bash -c "source ./lab.sh; $1" 2>&1); }
rm -rf "$T/lab/.vagrant"
expect "default hypervisor" virtualbox "$(sh_lib 'select_provider; echo $PROVIDER')"
expect "'setup vmware' is remembered" vmware_desktop "$(sh_lib 'uname() { echo Linux; }; select_provider vmware'; sh_lib 'uname() { echo Linux; }; select_provider; echo $PROVIDER')"
expect "... and the Vagrantfile follows it" vmware_desktop "$(prov)"
mkdir -p "$T/lab/.vagrant/machines/gw01/virtualbox"; echo id > "$T/lab/.vagrant/machines/gw01/virtualbox/id"
expect "VMs that already exist win over the saved choice" virtualbox "$(sh_lib 'select_provider; echo $PROVIDER')"
expect "... in the Vagrantfile too" virtualbox "$(prov)"
expect "switching with VMs in the folder is refused" refused "$(sh_lib 'select_provider vmware; echo switched' | grep -q switched && echo switched || echo refused)"
expect "... in the Vagrantfile too" "error: This folder already holds a lab made with virtualbox" "$(prov PTL_PROVIDER=vmware)"

printf '.encoding = "UTF-8"\ndisplayName = "kali"\nethernet0.present = "TRUE"\nethernet0.connectionType = "nat"\nethernet0.vnet = "vmnet8"\nethernet0.addressType = "generated"\nethernet1.connectionType = "nat"\n' > "$T/kali.vmx"
expect "Kali's .vmx: only adapter 0 moves to the LAN segment" \
  '.encoding = "UTF-8"|displayName = "kali"|ethernet0.addressType = "generated"|ethernet1.connectionType = "nat"|ethernet0.present = "TRUE"|ethernet0.startConnected = "TRUE"|ethernet0.connectionType = "pvn"|ethernet0.pvnID = "52 aa"' \
  "$(sh_lib "vmx_with_segment '$T/kali.vmx' '52 aa'" | paste -sd'|')"
printf 'pref.a = "1"\npref.namedPVNs.count = "1"\npref.namedPVNs0.name = "Testing"\npref.namedPVNs0.pvnID = "52 11"\n' > "$T/prefs"
sh_lib "prefs_with_segment '$T/prefs' ptl_edge '52 aa'" > "$T/prefs2"
want='pref.a = "1"|pref.namedPVNs0.name = "Testing"|pref.namedPVNs0.pvnID = "52 11"|pref.namedPVNs.count = "2"|pref.namedPVNs1.name = "ptl_edge"|pref.namedPVNs1.pvnID = "52 aa"'
expect "VMware preferences: the segment is added next to the user's own" "$want" "$(paste -sd'|' "$T/prefs2")"
expect "... and repeating it changes nothing" "$want" "$(sh_lib "prefs_with_segment '$T/prefs2' ptl_edge '52 aa'" | paste -sd'|')"
printf 'vmlist1.config = "/vm/kali one/kali.vmx"\nvmlist1.DisplayName = "Kali Linux"\nvmlist2.config = "folder1"\nvmlist2.DisplayName = "My folder"\n' > "$T/inv"
expect "VMware library: names and paths, folders skipped" $'Kali Linux\t/vm/kali one/kali.vmx' "$(sh_lib "library_vms '$T/inv'")"

url() { sh_lib "vagrant() { [[ \"\$*\" == 'ssh-config gw01' && -n '$2' ]] && printf 'Host gw01\\n  HostName $2\\n  Port 22\\n'; }; VMWARE=$1; scoreboard_url"; }
expect "scoreboard on VirtualBox: the forwarded port" "http://127.0.0.1:8090/" "$(url 0 '')"
expect "scoreboard on VMware: GW01's own address" "http://192.168.77.131:8090/" "$(url 1 192.168.77.131)"
expect "scoreboard on VMware with the lab off: says so" "(start the lab and run ./lab.sh info again)" "$(url 1 '')"

echo "== NAT isolation (Linux) =="
sed -n "/^cat > \/usr\/local\/sbin\/ptl-nat-guard <<'PY'/,/^PY\$/p" "$ROOT/tools/ptl-linux-net.sh" | sed '1d;$d' > "$T/ptl_nat_guard.py"
if PYTHONPATH="$T" python3 - <<'P'
import ipaddress as ip, ptl_nat_guard as g
def blocked(own, allowed):
    return {str(h) for n in g.peer_networks(own, allowed) for h in ip.ip_network(n)}
b = blocked("192.168.80.131/24", ["192.168.80.2", "8.8.8.8"])
want = {f"192.168.80.{i}" for i in range(3, 254)} - {"192.168.80.131"}
assert b == want, sorted(b ^ want)
b = blocked("172.16.4.9/22", ["172.16.7.200"])
assert "172.16.7.200" not in b and "172.16.4.9" not in b and len(b) == 1024 - 6, len(b)
print("  ok   blocks the other VMs; keeps itself, the PC, the gateway and the DHCP server")

# The guard runs every minute. With `ip` and `resolvectl` answered from here: it adds the
# routes that are missing, only those, and says something only when it had to add one.
import contextlib, io, json
class Out:
    def __init__(self, text=""): self.stdout = text
def guard(have):
    added = []
    def run(*cmd):
        if cmd[:6] == ("ip", "-j", "-4", "route", "show", "default"):
            return Out(json.dumps([{"dst": "default", "gateway": "192.168.80.2", "dev": "eth0"}]))
        if cmd[:6] == ("ip", "-j", "-4", "addr", "show", "dev"):
            return Out(json.dumps([{"addr_info": [{"local": "192.168.80.131", "prefixlen": 24}]}]))
        if cmd[:7] == ("ip", "-j", "-4", "route", "show", "type", "blackhole"):
            return Out(json.dumps([{"type": "blackhole", "dst": d} for d in have]))
        if cmd[0] == "resolvectl":
            return Out("Link 2 (eth0): 192.168.80.2")
        if cmd[:4] == ("ip", "route", "replace", "blackhole"):
            added.append(cmd[4])
        return Out()
    g.run, said = run, io.StringIO()
    with contextlib.redirect_stdout(said):
        assert g.main() == 0
    return added, said.getvalue()
every, said = guard([])
assert len(every) == 17 and "17 of 17 routes were missing" in said, (every, said)
kernel = [n[:-3] if n.endswith("/32") else n for n in every]     # the kernel shows a /32 bare
assert guard(kernel) == ([], ""), guard(kernel)
again, said = guard(kernel[:5] + kernel[7:])
assert again == every[5:7] and "2 of 17 routes were missing" in said, (again, said)
print("  ok   run again and again: it puts back only the routes that are gone, and is silent otherwise")
P
then :; else echo "  FAIL NAT isolation ranges"; fail=1; fi

net_sh=$(cat "$ROOT/tools/ptl-linux-net.sh")
# The part of the script that writes networkd's setting, run here with a scratch file and
# a systemctl that only counts: the file says what it must, and networkd is restarted when
# the file changes and only then.
keep_part=$(sed -n '/^KEEP=\/etc\/systemd\/networkd.conf.d\//,/^fi$/p' <<<"$net_sh" | sed "1s#.*#KEEP='$T/networkd.conf.d/10-ptl.conf'#")
keep_run() { ( systemctl() { echo "$*" >> "$T/systemctl"; }; eval "$keep_part" ) >/dev/null; }
: > "$T/systemctl"; keep_run; keep_run
expect "networkd is told to leave the guard's routes alone" "[Network]|ManageForeignRoutes=no" \
  "$(grep -v '^#' "$T/networkd.conf.d/10-ptl.conf" 2>/dev/null | paste -sd'|')"
expect "... and it is restarted for that once, not at every run" "restart systemd-networkd" "$(paste -sd'|' "$T/systemctl")"
expect "... and a timer runs the guard every minute, from boot" "OnBootSec=30s OnUnitActiveSec=1min Unit=ptl-nat-guard.service" \
  "$(sed -n "/ptl-nat-guard.timer <<'U'/,/^U\$/p" <<<"$net_sh" | grep -E '^(OnBootSec|OnUnitActiveSec|Unit)=' | paste -sd' ')"
expect "... both are enabled" 1 "$(grep -c '^systemctl enable -q ptl-nat-guard.service ptl-nat-guard.timer$' <<<"$net_sh")"

[ "$fail" -eq 0 ] && echo "providers: all checks passed"
exit "$fail"

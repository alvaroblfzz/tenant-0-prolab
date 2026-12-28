#!/usr/bin/env ruby
# On VMware, Vagrant loses a VM for half an hour when its name changes: its utility does
# not answer while the NAT card has valid leases under two host names. This checks the
# answer that tools/ptl-vmware-lease.rb gives instead. No VMware and no Vagrant needed:
# the plugin's driver is replaced by a small copy of the part that matters.
#
#   ruby tools/tests/test-vmware-lease.rb
#   PTL_VMWARE_PLUGIN=<unpacked vagrant-vmware-desktop gem> ruby ...   also checks that the
#                                     real plugin still asks for leases the same way
require "tmpdir"
require_relative "../ptl-vmware-lease"

$fails = 0
def expect(what, wanted, got)
  if wanted == got
    puts "  ok   #{what}"
  else
    puts "  FAIL #{what}\n       got:    #{got.inspect}\n       wanted: #{wanted.inspect}"
    $fails += 1
  end
end

NOW = Time.utc(2026, 12, 28, 20, 20, 0)
MAC = "00:0c:29:ab:cd:ef"
def lease(ip, starts, ends, mac: MAC, host: "vagrant", eol: "\n")
  rows = ["lease #{ip} {"]
  rows << "\tstarts 1 #{starts};" if starts
  rows << "\tends 1 #{ends};" if ends
  rows << "\thardware ethernet #{mac};"
  rows << "\tuid 01:#{mac};"
  rows << "\tclient-hostname \"#{host}\";" if host
  rows << "}"
  rows.join(eol) + eol
end
HEAD = "# All times in this file are in UTC (GMT), not your local timezone.\n\n"
boot    = lease("192.168.0.137", "2026/12/28 20:10:00", "2026/12/28 20:40:00")
renamed = lease("192.168.0.137", "2026/12/28 20:12:30", "2026/12/28 20:42:30", host: "web01")
other   = lease("192.168.0.140", "2026/12/28 20:11:00", "2026/12/28 20:41:00", mac: "00:0c:29:11:22:33", host: "dc01")
find = ->(text, mac = MAC) { PtlVmwareLease.newest(text, mac, NOW) }

puts "== reading VMware's DHCP leases =="
expect "one valid lease", "192.168.0.137", find.(HEAD + boot)
expect "the VM was renamed: two valid leases, two host names (where Vagrant's utility gives up)",
       "192.168.0.137", find.(HEAD + boot + other + renamed)
expect "a renewed lease", "192.168.0.137",
       find.(HEAD + boot + lease("192.168.0.137", "2026/12/28 20:15:00", "2026/12/28 20:45:00"))
expect "the address changed: the newest lease wins", "192.168.0.150",
       find.(HEAD + boot + lease("192.168.0.150", "2026/12/28 20:13:00", "2026/12/28 20:43:00", host: "web01"))
expect "the newest wins also when the file is not in order", "192.168.0.150",
       find.(HEAD + lease("192.168.0.150", "2026/12/28 20:13:00", "2026/12/28 20:43:00", host: "web01") + boot)
expect "an expired lease is not an address", nil,
       find.(HEAD + lease("192.168.0.137", "2026/12/28 19:00:00", "2026/12/28 19:30:00"))
expect "an expired lease does not hide the valid one", "192.168.0.137",
       find.(HEAD + lease("192.168.0.99", "2026/12/28 19:00:00", "2026/12/28 19:30:00") + boot)
expect "another card's lease is not this VM's", nil, find.(HEAD + other)
expect "the card is found whatever the case and the zeros", "192.168.0.137",
       find.(HEAD + lease("192.168.0.137", "2026/12/28 20:10:00", "2026/12/28 20:40:00", mac: "0:C:29:AB:CD:EF"))
expect "a lease with no dates counts", "192.168.0.137", find.(HEAD + lease("192.168.0.137", nil, nil))
expect "a lease that never ends counts", "192.168.0.137", find.(HEAD + lease("192.168.0.137", "2026/12/01 08:00:00", "never"))
expect "a client that sends no name", "192.168.0.137",
       find.(HEAD + lease("192.168.0.137", "2026/12/28 20:10:00", "2026/12/28 20:40:00", host: nil) +
             lease("192.168.0.137", "2026/12/28 20:15:00", "2026/12/28 20:45:00", host: nil))
expect "Windows line endings", "192.168.0.137",
       find.(lease("192.168.0.137", "2026/12/28 20:10:00", "2026/12/28 20:40:00", eol: "\r\n") +
             lease("192.168.0.137", "2026/12/28 20:12:30", "2026/12/28 20:42:30", host: "web01", eol: "\r\n"))
expect "a record cut short at the end of the file is ignored", "192.168.0.137",
       find.(HEAD + boot + "lease 192.168.0.200 {\n\tstarts 1 2026/12/28 20:19:00;\n\thardware ethernet #{MAC};\n")
expect "an empty file", nil, find.("")

puts "== behind the plugin's own lookup =="
expect "nothing to attach to without the plugin", :no_plugin, PtlVmwareLease.install!

# The part of HashiCorp::VagrantVMwareDesktop::Driver::Base that matters here.
module HashiCorp
  module VagrantVMwareDesktop
    module Driver
      class Base
        attr_accessor :utility, :asked
        # (the real one tries VMware Tools first; the lab turns that off)
        def read_ip(_enable_vmrun_ip_lookup = true)
          read_dhcp_lease("vmnet8", MAC)
        end

        protected

        def read_dhcp_lease(vmnet, mac)
          (@asked ||= []) << [vmnet, mac]
          @utility
        end
      end
    end
  end
end

Dir.mktmpdir do |dir|
  file = File.join(dir, "vmnetdhcp.leases")
  ENV["PTL_VMWARE_LEASES"] = file
  far = Time.now.utc + 3600
  stamp = ->(t) { t.strftime("%Y/%m/%d %H:%M:%S") }
  valid = ->(ip, host) { lease(ip, stamp.(Time.now.utc - 60), stamp.(far), host: host) }

  expect "attached to the plugin's driver", :installed, PtlVmwareLease.install!
  expect "attached once, however often the Vagrantfile is read", [:installed, 1],
         [PtlVmwareLease.install!, HashiCorp::VagrantVMwareDesktop::Driver::Base.ancestors.count(PtlVmwareLease::Driver)]
  driver = HashiCorp::VagrantVMwareDesktop::Driver::Base.new
  quiet = lambda do |&blk|
    old, $stderr = $stderr, File.open(File::NULL, "w")
    begin blk.call ensure $stderr.close; $stderr = old end
  end

  expect "nothing known yet: no address, as before", nil, quiet.call { driver.read_ip(false) }
  File.write(file, valid.("192.168.0.137", "vagrant") + valid.("192.168.0.137", "web01"))
  driver.utility = "192.168.0.137"
  expect "the utility's answer is used when it has one", "192.168.0.137", driver.read_ip(false)
  driver.utility = nil
  expect "the utility gives up after the rename: the lease file answers", "192.168.0.137", quiet.call { driver.read_ip(false) }
  File.write(file, valid.("192.168.0.137", "vagrant") + valid.("192.168.0.151", "web01"))
  expect "and it follows the VM to a new address", "192.168.0.151", quiet.call { driver.read_ip(false) }
  expect "the plugin was asked the usual question", ["vmnet8", MAC], driver.asked.last
  File.delete(file)
  expect "no lease file to read: the address this run was using", "192.168.0.151", quiet.call { driver.read_ip(false) }
  File.write(file, "")
  expect "an empty lease file: the same", "192.168.0.151", quiet.call { driver.read_ip(false) }
  ENV.delete("PTL_VMWARE_LEASES")
end

# A plugin that no longer has that method is left alone.
PtlVmwareLease.instance_variable_get(:@warned).clear
gone = Class.new
HashiCorp::VagrantVMwareDesktop::Driver.send(:remove_const, :Base)
HashiCorp::VagrantVMwareDesktop::Driver.const_set(:Base, gone)
old, $stderr = $stderr, File.open(File::NULL, "w")
result = PtlVmwareLease.install!
$stderr.close
$stderr = old
expect "a plugin that looks up addresses another way is left untouched", [:changed, false],
       [result, gone.ancestors.include?(PtlVmwareLease::Driver)]

if (plugin = ENV["PTL_VMWARE_PLUGIN"].to_s) != ""
  puts "== the real plugin (#{File.basename(plugin)}) =="
  src = File.read(File.join(plugin, "lib", "vagrant-vmware-desktop", "driver", "base.rb"))
  expect "its driver is still HashiCorp::VagrantVMwareDesktop::Driver::Base", true,
         src.match?(/module HashiCorp\s+module VagrantVMwareDesktop\s+module Driver\b.*?class Base\b/m)
  expect "it still reads leases with read_dhcp_lease(vmnet, mac)", true, src.match?(/^\s*def read_dhcp_lease\(vmnet, mac\)/)
  expect "and read_ip still goes through it", true, src[/def read_ip\b.*?^        end$/m].to_s.include?("read_dhcp_lease(")
end

puts
if $fails.zero?
  puts "vmware lease fallback: all checks passed"
else
  puts "#{$fails} check(s) FAILED"
  exit 1
end

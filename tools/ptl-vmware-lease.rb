# Tenant 0 on VMware: the address of a VM's NAT card, when Vagrant cannot find it.
#
# Vagrant reaches each VM at the address that VMware's DHCP server gave to its NAT card,
# and it asks its own VMware utility for that address. The utility answers nothing while
# a card holds two valid leases under different host names: it takes them for two
# machines ("Multiple valid lease entries found"). A VM whose name has just changed is in
# exactly that state until its previous lease runs out, 30 minutes by default. Vagrant
# renames the Linux VMs at their first boot and Ansible renames the Windows ones, so
# Vagrant then reports that the machine "is not yet ready for SSH" and the build stops.
#
# The Vagrantfile loads this file on VMware. When the utility has no answer, the address
# is read from the same lease file: the newest valid lease of that card, since the server
# writes them in order. Failing that, it is the address this Vagrant run was already
# using for the card.
#
# The other lookup Vagrant has, through VMware Tools, stays off in the Vagrantfile: Tools
# may report the VM's lab address, and the host cannot reach that one (on purpose).
#
# PTL_VMWARE_LEASES=<file> reads another lease file (tools/tests/test-vmware-lease.rb).
require "time"

module PtlVmwareLease
  RECORD = /^[ \t]*lease[ \t]+(\d{1,3}(?:\.\d{1,3}){3})[ \t]*\{(.*?)\}/m
  CARD   = /^\s*hardware\s+ethernet\s+([0-9a-f:.-]+)\s*;/i
  STAMP  = %r{(\d{4})/(\d{1,2})/(\d{1,2})\s+(\d{1,2}):(\d{1,2}):(\d{1,2})}

  @known  = {}   # card => the last address found for it in this run
  @warned = {}

  class << self
    # 00:0C:29:1:2:3 and 00-0c-29-01-02-03 are the same card.
    def card(mac)
      mac.to_s.strip.downcase.split(/[:-]/).map { |b| b.rjust(2, "0") }.join(":")
    end

    # When a lease starts or ends (UTC, as the server writes it); nil when it says no date.
    def stamp(body, word)
      line = body[/^\s*#{word}\s+([^;]*);/i, 1] or return nil
      m = STAMP.match(line) or return nil
      Time.utc(*m.captures.map(&:to_i))
    end

    # The address of the newest lease of a card that is still valid, or nil.
    def newest(text, mac, now = Time.now.utc)
      want = card(mac)
      best = nil
      text.scan(RECORD).each_with_index do |(address, body), i|
        next unless card(body[CARD, 1]) == want
        ends = stamp(body, "ends")
        next if ends && ends < now
        key = [stamp(body, "starts") || Time.at(0).utc, i]
        best = [key, address] if best.nil? || (key <=> best[0]) > 0
      end
      best && best[1]
    end

    # Where VMware keeps the leases of a network: one file for all of them on Windows, one
    # per network on Linux.
    def files(vmnet)
      return [ENV["PTL_VMWARE_LEASES"]] unless ENV["PTL_VMWARE_LEASES"].to_s.empty?
      found = []
      data = ENV["ProgramData"] || ENV["ALLUSERSPROFILE"]
      found << File.join(data, "VMware", "vmnetdhcp.leases") if data
      found << "/etc/vmware/#{vmnet}/dhcpd/dhcpd.leases"
      found
    end

    def from_files(vmnet, mac)
      files(vmnet).each do |path|
        begin
          ip = newest(File.binread(path), mac)
          return ip if ip
        rescue SystemCallError => e
          next if e.is_a?(Errno::ENOENT)
          say("Tenant 0: could not read VMware's DHCP leases (#{path}): #{e.message}")
        end
      end
      nil
    end

    # What Vagrant gets when its utility has no address for a card.
    def fallback(vmnet, mac)
      ip = from_files(vmnet, mac)
      say("Tenant 0: VMware's utility has no address for #{card(mac)}; using #{ip}, its newest DHCP lease.") if ip
      ip || @known[card(mac)]
    rescue StandardError => e
      say("Tenant 0: the lookup in VMware's DHCP leases failed: #{e.class}: #{e.message}")
      @known[card(mac)]
    end

    def remember(mac, ip)
      @known[card(mac)] = ip unless ip.to_s.empty?
    end

    # Once per message: Vagrant asks for the same address many times in a row.
    def say(text)
      return if @warned[text]
      @warned[text] = true
      $stderr.puts text   # (not `warn`: Vagrant runs Ruby with its warnings off)
    end

    # Puts the fallback behind the plugin's own lookup. Returns what it did.
    def install!
      return :no_plugin unless defined?(::HashiCorp::VagrantVMwareDesktop)
      driver = ::HashiCorp::VagrantVMwareDesktop::Driver::Base
      return :installed if driver.ancestors.include?(Driver)
      unless driver.method_defined?(:read_dhcp_lease) || driver.private_method_defined?(:read_dhcp_lease)
        say("Tenant 0: this version of the Vagrant plugin for VMware looks up addresses another way; " \
            "if a VM is reported as not ready right after its name changes, wait 30 minutes and repeat.")
        return :changed
      end
      driver.prepend(Driver)
      :installed
    rescue StandardError, LoadError => e
      say("Tenant 0: could not load the Vagrant plugin for VMware: #{e.class}: #{e.message}")
      :failed
    end
  end

  # Goes in front of the plugin's driver: same question, same answer, plus the fallback.
  module Driver
    def read_dhcp_lease(vmnet, mac)
      ip = super
      ip = PtlVmwareLease.fallback(vmnet, mac) if ip.to_s.empty?
      PtlVmwareLease.remember(mac, ip)
      ip
    end
  end
end

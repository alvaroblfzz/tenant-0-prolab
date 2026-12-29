# Lessons learned

Real problems that came up while building the lab and how they were solved.

## Windows and Ansible

- **WinRM rejects accounts without a password.**
- **Local accounts other than the built-in Administrator connect remotely without
  admin rights** (*UAC remote restrictions*). Fixed with
  `LocalAccountTokenFilterPolicy = 1`.
- **32-bit PowerShell doesn't have `Get-LocalUser`.** Use the 64-bit one or
  `net user`.
- **Promoting a domain controller removes its local accounts.** Afterwards you log
  in as `CORP\user`.
- **Ansible ignores `ansible.cfg` in world-writable folders**, such as a Windows
  drive mounted in WSL. Running Ansible inside GW01 avoids the problem altogether.
- **With WinRM over NTLM, the `microsoft.ad` modules can't reuse the session to
  talk to the domain** (NTLM doesn't delegate credentials: the *double hop*
  problem). Credentials are passed via `module_defaults` for the
  `group/microsoft.ad.domain` group (`domain_username` and `domain_password`).
  With Kerberos + delegation, or with CredSSP, it wouldn't be needed.
- **On Windows 10/11, the built-in ping rule only accepts pings from the same
  subnet.** From the management network they don't respond even when WinRM works.
  Create your own ICMPv4 rule for all profiles.

## Building the lab with Vagrant + Ansible

The lab's VMs are provisioned from inside GW01 (`ansible_local`).
These came up making a clean build survive the day-to-day stop/start, especially
on slow hosts (VirtualBox nested under Hyper-V):

- **Windows boxes can lose the static lab IP after a reboot.** Some
  `gusztavvargadr` builds don't apply the Vagrant private-network IP (the lab NIC
  stays in APIPA, 169.254.x.x), and the reboot the domain join triggers can reset
  it. GW01 reaches the Windows hosts over that lab IP, so an Ansible fix can't help
  — the host is already unreachable. `tools/ptl-win-ip.ps1` runs over Vagrant's own
  WinRM/NAT channel (independent of the lab NIC): it sets the IP and registers a
  startup task that re-asserts it on every boot.
- **WEB01 silently loses its route back to the edge after a plain reboot.** The
  `ptl-lab-routes` oneshot ran a single `ip route replace … via GW01` per subnet;
  on a slow boot it started before the lab NIC had its address (`network-online.target`
  only waits for the management NIC), the command failed with "Network is
  unreachable", and the routes — including the return route to the edge — were never
  installed. The edge→WEB01 DNAT still fired, but WEB01 couldn't answer the attacker,
  so `rp_filter` dropped the forwarded SYN: the portal was unreachable from Kali
  while the scoreboard (a container local to GW01) kept working, and `verify` (run
  from inside) stayed green. The routes now live in a script (`ptl-lab-routes.sh`)
  that retries until GW01 is on-link. GW01 keeps the attacker's real source IP (no
  SNAT), so this return route is what makes the web answer the edge at all.
  That was only half of it: the routes were also lost after a boot that went well
  (see "After every `lab stop` and `lab start`" below).
- **A Windows guest can freeze from the inside under Hyper-V.** With VirtualBox on
  the Hyper-V backend (NEM) a Windows VM can stop dead while VirtualBox still says
  `running`: its clock stops, the screen never changes, WinRM goes silent, and there
  is no crash or error in `VBox.log` (only endless `NEM/CPU0/ExitHalt`). Ansible then
  fails with `UNREACHABLE … No route to host` (ARP gets no answer) on a host that
  will never reply. Seen live on DC01, 40 minutes after it had booted fine, with
  29 GB of host RAM free and the other VMs healthy. VirtualBox never restarts such a
  VM, so `tools/ptl-watchdog.ps1` does: while `up`/`provision` run (and with
  `lab watch`) it checks each Windows VM's WinRM through its NAT port forward and,
  only if that is silent, whether the screenshot has been pixel-identical for 10
  minutes. Then it hard-resets the VM (at most 3 times, 15 min apart); the startup
  task from `ptl-win-ip.ps1` brings the lab IP back and Ansible carries on. `up` and
  `provision` repeat themselves (max twice) when the watchdog had to reset a VM.
  VMs boot one after another already (Vagrant + VirtualBox do not parallelize), so
  the freeze is not a boot race.
- **The join reboot can outlast the WinRM read timeout** on a slow host, failing the
  play with "Read timed out" even though the join succeeded. The deploy inventory
  raises `ansible_winrm_read_timeout_sec` / `…operation_timeout_sec`; a re-run of
  `provision` also resumes.
- **One failing weakness role used to cancel everything after it.** When a role fails,
  Ansible drops that host from every later play, and when the only host of a play fails
  it ends the whole run ("no more hosts left"). The first live run of the current line
  failed obj-13 (the last objective, on DC01) and so never ran the FS01 deploy share
  (obj-06) or the management hardening; every run exposed one bug and hid the rest.
  Weakness roles now go through `ansible/vulns/guarded_role.yml`: a failure is recorded
  in `ptl_deferred`, the next role runs, and `ansible/vulns/summary.yml` fails the run
  at the very end (after the hardening) listing what was not planted, so one pass shows
  every problem and `lab provision` retries only what is missing.
- **icacls cannot grant access to a SID that maps to no account.** obj-13's vault is
  readable only by a group that does not exist (domain SID + RID 31337). `icacls
  /grant "*S-1-5-21-...-31337:RX"` fails with "No mapping between account names and
  security IDs was done" even with the `*SID` syntax. The DACLs are written through
  .NET (`FileSecurity`/`DirectorySecurity`), which stores the raw SID, and the task
  reads them back.
- **The portal is HTTP-only.** GW01 publishes only `:80` (plus the bank's Grafana on
  `:3000`); `:443` is rejected fast so
  a browser that auto-upgrades `http→https` fails at once instead of hanging. Enter
  `http://10.50.0.1/` explicitly.
- **Grafana tells anyone its own name.** Whatever `domain` says in `grafana.ini` ends up in
  the source of the login page (`appUrl`), readable without signing in. The client sites
  are meant to be found by fuzzing, so opening `:3000` by IP gave one away. The file sets
  no `domain` now, and `validate-deploy.py` looks for client names in every page.
- **A big wordlist broke the proxy, not the sites.** nginx opened a new connection to the
  site for every request, so a `gobuster` with 86,000 of them used up the container's
  outgoing ports (`connect() failed (99: Address not available)`): from then on everything
  was a 502, and real pages were missing from the results. With `keepalive` in an
  `upstream` block the same scan gives no errors and is several times faster.
- **A bind-mounted nginx config isn't reloaded by `docker compose up`.** Changing
  `web/proxy/default.conf` and re-provisioning left the proxy serving its old vhost
  map (the bare IP reached the wrong app) until the container was recreated;
  `web01_deploy` now force-recreates the proxy so it always runs the current config.
- **On VMware, Vagrant loses a VM for half an hour when its name changes.** Vagrant
  finds each VM through the DHCP lease of its NAT card, and asks its VMware utility
  for it. The utility gives no answer while a card has valid leases under two host
  names, because it takes them for two machines, and that is what a rename leaves
  behind: Vagrant renames a Linux VM at its first boot and restarts its network, and
  the lease it had under the box's name stays valid for 30 minutes. The first live
  build on VMware stopped right there, at the first VM, with `not yet ready for SSH`.
  Vagrant's other lookup, through VMware Tools, would have hidden it, but the lab
  keeps it off: Tools may report the lab address, which the host cannot reach.
  `tools/ptl-vmware-lease.rb` now answers when the utility does not, with the newest
  valid lease of that card in the same file, and CI checks it on Windows against the
  real utility. On the first complete build it answered for three of the five VMs: the
  two Linux ones and the Windows 10 one.
- **Vagrant marks a VM as provisioned before its first configuration ends.** After a
  configuration that failed half way, `vagrant up` says `Machine already provisioned`
  and does nothing, so repeating `lab up` did not carry on: it could even announce a
  lab that was never configured. `lab up` now runs `vagrant up --provision` until a
  configuration has finished once (it then writes `.vagrant/ptl/configured`), and a
  plain `vagrant up` from then on. Destroying a VM clears that mark.
- **A slow disk broke VMs that were running while the next image arrived.** Vagrant
  fetches each VM's image right before it creates that VM, so the Windows images (about
  10 GB each, then unpacked) were written while the first VMs were already on. On a PC
  with a budget SSD that kept the disk busy enough for a guest's write to take 42
  seconds: WEB01 reset its disk controller and never accepted SSH again
  (`SSH connection was reset`), and DC01 restarted itself half way through its setup.
  With the VMs off, the same image was checked and unpacked in three and a half
  minutes. When the whole lab is brought up, the first VM now fetches the images of
  all of them before it is created (a trigger in the Vagrantfile;
  `tools/tests/test-boxes-first.sh` proves the order with real Vagrant), a dropped SSH
  session is tried again, and `diagnose` says how to replace a VM that stays broken.
- **After every `lab stop` and `lab start`, WEB01 had lost its routes, on both hypervisors.**
  Two sets of routes were added from outside systemd-networkd: the ones that take WEB01
  to the players' network and the domain through GW01, and, on VMware, the blackhole
  routes that keep it away from the other VMs on the shared NAT network. At each start
  Vagrant runs `netplan apply`, and systemd-networkd configures every NIC again. It
  deletes the routes it did not add, and it puts the lab NIC's address back: a NIC that
  loses its last address has every route through it dropped by the kernel, without a
  word. Nine seconds after boot the routes were gone. The sites were up and no player
  could open them, the pivot led nowhere, and on VMware WEB01 answered the other VMs.
  A timer was there to put the routes back, and it had never run twice: its unit was a
  oneshot with `RemainAfterExit=yes`, which stays "active", and a timer does not start
  a unit that is active. A fresh build never showed any of this, because the routes
  are added last, and `lab verify` asked from inside, where no route is needed. It came
  out on the first restart of a lab on VMware, when `verify` found the NAT isolation
  gone; the real-VM run on GitHub then showed the same loss on VirtualBox. Now
  systemd-networkd adds the lab routes itself, with the lab NIC's address (a drop-in
  for the NIC's unit), and is told to leave foreign routes alone
  (`ManageForeignRoutes=no`) for the isolation. Behind both, a timer that does run puts
  back whatever is missing, every minute. `lab verify` asks WEB01 for its routes, opens
  the site from GW01's address on the players' network and judges the backup job by
  its last run (any run that had ever reached FS01 used to be enough), and
  `tools/tests/test-routes-stay.sh` runs the lab's script and role on a real systemd,
  in a container, where each of these failures is reproduced first.
- **On VirtualBox, the Windows images forwarded remote desktop on every address of the
  computer.** A forwarded port with no host address listens on all of them, the one on
  the home or office network included. Vagrant's own forwards (SSH, WinRM) and the
  lab's scoreboard are on `127.0.0.1`, but the Windows images add one more in their own
  Vagrantfile, 3389 to 53389, with no address, and the lab had turned it off only on
  VMware. So the logon screen of every Windows VM of a vulnerable lab could be reached
  from the network the computer was on, wherever the computer's own firewall let it
  through. It was found by reading the images' source while writing down how the lab
  is kept apart, not on a live lab. The Vagrantfile now turns that forward off on
  VirtualBox too, and `tools/tests/test-host-ports.sh` runs real Vagrant with the
  Vagrantfile those images carry and checks that every port left is on `127.0.0.1`. A
  lab built before this keeps the old forward until its VMs are started again with the
  new files (`lab stop`, then `lab start`).
- **VMware's own service can stop right after starting, and Vagrant then fails before
  it does anything.** On VMware, Vagrant asks for the computer's networks through
  `vmrest`, Workstation's REST service, which Vagrant's VMware utility starts on demand.
  On a healthy lab it once exited 1.4 seconds after starting: `lab verify` stopped with
  `An error was encountered while generating the current list of available VMware
  adapters`, and the same command passed three minutes later with nothing changed in
  between. The wrappers now take that message for a temporary failure (`up` and
  `provision` repeat the run by themselves) and `diagnose` explains it. Vagrant wraps
  its messages, so a signature has to fit on one of their lines: this one is matched by
  its second line.
- **Ansible Galaxy went offline for days, and no lab could be built.** GW01 used to
  download its three collections from Galaxy: the last download of a build that
  takes hours, and always the newest version. In December 2026 the Galaxy team
  took the site down over a security incident, with no return date, and every new
  build ended in `503 Service Unavailable`. GW01 now installs one pinned release
  of the `ansible` package from PyPI (`ansible/requirements.txt`), which brings
  the same collections, and takes nothing from Galaxy. Because that release is
  not the newest, CI checks every module and option the playbooks use against it
  (`tools/tests/test-collections.py`).

## A Windows Server 2025 domain changes the toolbox

The Windows boxes are Server 2025 and the lab leaves the domain's defaults alone,
which is what a new domain looks like today. Two of them reach the player:

- **LDAP signing is required.** A script that binds over plain LDAP through `ldap3`
  without signing gets `strongerAuthRequired`: `targetedKerberoast.py` and Impacket's
  `dacledit.py` do, while `bloodyAD`, NetExec, Impacket's own LDAP client (0.13+) and
  `bloodhound-python` 1.9+ sign. The scenario sheets name the tools that work, and
  LDAPS is not a way round it in lite, because there is no CA.
- **A roasted ticket is AES, not RC4.** Since Server 2019 the KDC encrypts a service
  ticket with the strongest type the account supports, whatever the client asks
  for. The lab's weak service account is still cracked in seconds, as
  `$krb5tgs$18$` with hashcat mode 19700; the sheets had promised RC4 and mode 13100.

## The page source is part of the game

- **Comments meant for the author were served to the player.** Three pages said in
  their HTML what the weakness was ("the host is command-injectable"). A PHP comment
  stays on the server; an HTML one does not. `validate-deploy.py` now reads every
  page the sites serve and fails on author notes, on links that go nowhere and on
  anchors without a target.

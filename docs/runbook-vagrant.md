# Runbook — bringing up the downloadable CTF with `vagrant up`

This is the operator runbook for the **downloadable, self-contained** challenge
(a GOAD-style web + Active Directory pentesting lab). One `vagrant up` builds the whole topology and
Ansible provisions it end to end: routing + firewall, the AD domain, the web
stack, the scoreboard, and the weaknesses — with **random flags per deployment**.

> **Players and organizers:** start with [getting-started.md](getting-started.md)
> (`lab setup` → `lab up`). This runbook covers the internals.
>
> The **lite** profile (default) is 5 VMs. The player brings their own Kali and
> attaches it to the edge network.

---

## 0. What comes up (lite profile)

| VM | Role | Network | IP | RAM |
|---|---|---|---|---|
| `gw01` | Router / firewall (nftables) + scoreboard + **Ansible controller** | all segments | `.1` on each | 2 GB |
| `web01` | Docker: the three client sites + the provider's site + tenant DB + proxy; root backup job → FS01 | dmz | `10.10.50.10` | 4 GB |
| `dc01` | Domain controller `corp.purplelab.internal` | servers | `10.10.10.10` | 4 GB |
| `ws01` | Windows 10 workstation (domain member) | users | `10.10.20.101` | 4 GB |
| `fs01` | Windows Server file server (domain member): Deploy + HostingBackups shares | servers | `10.10.10.30` | 3 GB |

Networks (VirtualBox internal networks or VMware LAN segments, prefix `ptl_`): edge `10.50.0.0/24`,
dmz `10.10.50.0/24`, servers `10.10.10.0/24`, users `10.10.20.0/24`,
(+ storage `10.10.40.0/24` in the **extended** profile).

The lite VMs take about **17 GB of RAM** (22 GB on the host, more with your Kali)
and ~80 GB of disk, plus ~25 GB of downloads the first time. The **extended** profile takes
about 33 GB of RAM (38 GB on the host) and ~110 GB of disk.

---

## 1. Host prerequisites

Only **VirtualBox 7.x** and **Vagrant 2.4+** on the host (`lab setup` installs both).
VMware Workstation Pro is the other option, see
[section 1b](#1b-vmware-instead-of-virtualbox).
**Ansible is not needed on the host**: GW01 — already plugged into every lab network —
is the Ansible controller. On its first `up`, `tools/controller-setup.sh` installs
Ansible + pywinrm in a venv inside GW01 and copies the per-VM SSH keys Vagrant
generated. Ansible is one pinned release of the `ansible` package from PyPI
(`ansible/requirements.txt`): it brings ansible-core and the collections the
playbooks use (`ansible/requirements.yml`), so nothing comes from Ansible Galaxy. Then
the `ansible_local` provisioner runs `site.yml` from `/vagrant` (the repo, shared
**only** with GW01).

The lab-default credentials live in `ansible/deploy/inventory/group_vars/all.yml`
(a **deliberately vulnerable** lab: lab defaults, not secrets; no vault password).

The `Vagrantfile` auto-detects a Windows host with Hyper-V active (WSL2, Docker
Desktop, VBS) and then defaults to 1 vCPU per VM, a 1800 s boot timeout and no
paravirtualization on the Windows guests. Override with `PTL_CPUS`,
`PTL_BOOT_TIMEOUT`, `PTL_PARAVIRT`.

**Ubuntu box:** `bento/ubuntu-24.04` until 31 December 2026, when Vagrant Cloud (the only
place bento publishes) closes, and also later on computers that already have it. Otherwise
`gusztavvargadr/ubuntu-server`, the same Ubuntu 24.04 from the registry of the Windows
boxes. `PTL_LINUX_BOX=bento|gusztavvargadr` forces one; the **linux-vms** workflow boots
GW01 and WEB01 with either.

On that kind of host a Windows guest can also hang from the inside while VirtualBox
reports it as running (no crash, no log line). `lab.ps1` starts
`tools/ptl-watchdog.ps1` during `up` and `provision`: it hard-resets a Windows VM
whose WinRM has been silent with an unchanged screen for 10 minutes, and `up` /
`provision` repeat themselves (max twice) afterwards. `PTL_WATCHDOG=0` turns it off;
`lab watch` runs it on its own. Tests: `pwsh tools/tests/test-powershell.ps1`.

Both wrappers (`lab.ps1`, `lab.sh`) also repeat `up` / `provision` (max twice, after
`PTL_RETRY_PAUSE` seconds, default 30) when the failure looks temporary: an unreachable
guest, a WinRM or download timeout, a name-resolution blip. A real failed task is never
repeated, so a genuine bug still stops the run at once instead of looping.
Test: `bash tools/tests/test-wrapper-retry.sh`.

On VMware, Vagrant finds each VM through the DHCP lease of its NAT card, which it asks its
VMware utility for, and the utility has no answer for half an hour after a VM changes its
name (two valid leases under two host names). `tools/ptl-vmware-lease.rb`, loaded by the
Vagrantfile, then reads the newest valid lease of that card from VMware's lease file.
Tests: `ruby tools/tests/test-vmware-lease.rb`, and the **vmware-windows** workflow, which
asks the real utility on Windows.

Vagrant fetches a VM's image right before it creates that VM. Downloading and unpacking
10 GB keeps a slow disk busy enough to break the VMs that are already running, so when
the whole lab is brought up (`vagrant up` with no VM named) a trigger on the first VM
fetches the images of all of them first. `vagrant up web01` fetches only what it needs.
A download that fails stops the build there, before any VM exists. If the step itself
breaks for any other reason, it says so and the build goes on the old way, each image
when its VM is created.
Test: `bash tools/tests/test-boxes-first.sh` (real Vagrant, no VM is created).

---

## 2. One-command bring-up

```bash
cd tenant-0-prolab
vagrant up                 # lite (default)
# PROFILE=extended vagrant up   # adds DC02 / WS02 / MSSQL01 / BKP01 (experimental)
```

Vagrant boots all the VMs and then, **on the last VM**, runs the Ansible
provisioner once against the whole inventory (`ansible/deploy/site.yml`, `limit=all`).
That playbook runs these layers in order:

0. **Prep** — enable DC01's built-in `Administrator` with the known password
   *before* the promo (see §5, credential handoff).
1. **Routing + firewall** — `lab_routing` / `win_lab_routing` route the lab subnets
   via GW01; `gw01_firewall` segments the networks and port-forwards edge→WEB01 :80
   and :3000 (the bank's Grafana).
2. **Base domain** — `dominio.yml` (forest/promo), `ad-estructura.yml` (OUs, users,
   groups, service accounts), `unir-dominio.yml` (WS01 and FS01 join the domain).
3. **Container deploy** — `deploy.yml`: the web stack on WEB01 and the scoreboard on
   GW01, with this deployment's flags/creds injected.
4. **Weaknesses** — `vulns.yml`: one role per scenario (the WEB01 backup hook + the AD scenarios on DC01, FS01 and WS01).

Boot order is `web01 → dc01 → ws01 → fs01 → gw01`: GW01 comes up last and its
provisioners (`controller`, then `lab`) configure the whole lab at once.

To re-run **only** the provisioning (without destroying the VMs):

```bash
./lab.sh provision                                   # = vagrant provision --provision-with lab-ip,controller,lab
vagrant ssh gw01 -c "cd /vagrant && ansible-playbook -i ansible/deploy/inventory/vagrant.yml ansible/deploy/site.yml --limit web01"
```

A plain `vagrant up` does not finish a build that stopped half way: Vagrant marks a VM as
provisioned before its first configuration ends, and afterwards skips it (`Machine already
provisioned`). `lab up` runs `vagrant up --provision` until a configuration has finished
once, when it writes `.vagrant/ptl/configured`; by hand, use `vagrant up --provision`.

The inventory `ansible/deploy/inventory/vagrant.yml` is **generated by the
Vagrantfile** (git-ignored) next to `group_vars/` and `host_vars/`, so every
playbook — including the ones imported from `ansible/` and `ansible/vulns/` —
loads the lab variables. From GW01, Linux hosts are reached over SSH on their lab
IP and Windows hosts over WinRM (HTTP 5985) on their lab IP.

---

## 1b. VMware instead of VirtualBox

Same `Vagrantfile`, same VMs, same playbooks. What changes, and why:

| | VirtualBox | VMware Workstation |
|---|---|---|
| Vagrant provider | `virtualbox` (built in) | `vmware_desktop`: plugin `vagrant-vmware-desktop` + the Vagrant VMware Utility service |
| Lab networks | internal networks `ptl_*` | LAN segments `ptl_*` (`connectionType = "pvn"`). Not Vagrant `private_network`: that creates host-only networks where the host takes `.1`, GW01's address |
| Lab IP | set by Vagrant on Linux, `ptl-win-ip.ps1` on Windows | `tools/ptl-linux-net.sh` on Linux, `ptl-win-ip.ps1 -LabMac` on Windows, both by MAC address |
| NAT adapter | one private NAT per VM | one NAT network shared by all the VMs, so each guest blocks the others there (a firewall rule on Windows; on Linux `ptl-nat-guard`, blackhole routes that a timer re-checks every minute and that systemd-networkd is told not to delete). `lab verify` tests it |
| Access from the host | ports forwarded on `127.0.0.1` | none forwarded: the host uses each VM's NAT address (`vagrant ssh-config gw01`; `lab info` shows the scoreboard's). VMware would publish them on every address of the host, and 26H1+ ignores the ones Vagrant's utility adds |
| Freeze watchdog | on | not used (that hang is VirtualBox on Hyper-V) |

**Which one is used:** `PTL_PROVIDER` (or `vagrant up --provider`), then the one the
existing VMs were made with, then the one saved in `.vagrant/ptl/provider` by
`lab setup|install|up vmware`, then VirtualBox. A folder holds one lab, on one
hypervisor: to change, `lab destroy` first or use a second copy of the folder.

**Versions:** Workstation 17.5 or newer (the boxes use virtual hardware 21). From 26H1 on,
Workstation for Windows is a 64-bit program with its settings in the 64-bit half of the
registry, and the Vagrant VMware Utility (1.0.24) only reads the 32-bit one
([issue 177](https://github.com/hashicorp/vagrant-vmware-desktop/issues/177)).
`lab setup vmware` copies there what the utility reads (`Repair-VmwareRegistry` in
`tools/ptl-vmware.ps1`), and `lab check` tells when it has to be done again.
`tools/tests/test-vmware-windows.ps1` tests it in CI, on Windows and with the real utility.

---

## 3. Attach the player's Kali

The challenge does not ship an attacker box. In VirtualBox, attach your Kali to the
internal network **`ptl_edge`** (in VMware, the LAN segment of the same name; `lab kali`
does either) with a static address in `10.50.0.0/24`:

- IP `10.50.0.100`, mask `/24`, gateway `10.50.0.1` (GW01).

From Kali the only things reachable are:

- the web server: `http://10.50.0.1/` (GW01 DNATs :80 → WEB01) redirects to the
  provider's site, `http://tenant0.lab/`, so that name goes into Kali's `/etc/hosts`. The
  client sites are subdomains of it that the player finds by fuzzing (their names are in
  `web/proxy/default.conf`), and they go there too;
- the bank's Grafana on `:3000` (DNAT → WEB01:3000, no proxy in front);
- the scoreboard: `http://10.50.0.1:8090/`.

Everything else in the lab is behind GW01 and only reachable after the WEB01 foothold.

---

## 4. Verify each layer

```bash
./lab.sh verify          # Windows: .\lab.ps1 verify   (runs tools/verify-lab.sh inside GW01)
```

It checks: every VM reachable from the controller, GW01 nftables + scoreboard, the 7
web containers, that WEB01 answers by name and the bare IP redirects, that WEB01 still
has its routes through GW01 and answers the players' network, the foothold
flag's format, that the repo is **not** shared into WEB01, the management logins are closed, the domain and the DC name (DC01), WS01's
and FS01's membership, FS01's shares, that the domain DNS answers only
`10.10.10.10`, and that WEB01's backup job reaches FS01.

**Flags (organizer only):** written to `soluciones/flags.txt` on the host (through
GW01's `/vagrant` share; git-ignored). Never give it to players. The set is also kept
in `.vagrant/ptl/flags.json` and reused by every run of this lab, so re-applying a
single play or rebuilding one VM never desyncs the scoreboard; `lab destroy` deletes it,
so the next lab gets new flags (after a plain `vagrant destroy`, delete the file yourself).

---

## 5. The credential handoff (the one thing to watch)

Promoting the first domain controller makes DC01 authenticate against AD instead of
its local SAM, so the `vagrant` account the provisioner used **stops working** right
after the promo — and every later DC play would fail to reconnect. This is handled:

- `site.yml`'s **prep play** (step 0) connects as `vagrant` *before* the promo and
  enables the built-in **Administrator** with `domain_admin_password`.
- `ansible/deploy/inventory/host_vars/dc01.yml` then reaches DC01 as **`Administrator` over
  NTLM**. A bare `Administrator` resolves to the **local** admin before the promo and
  the **domain** admin after it (same password), so one login survives the switch.

```mermaid
sequenceDiagram
    participant A as Ansible on GW01
    participant D as DC01
    Note over D: a plain Windows Server:<br/>logons are checked against its local SAM
    A->>D: prep play, as vagrant: enable the built-in<br/>Administrator with domain_admin_password
    A->>D: dominio.yml, as Administrator (NTLM):<br/>promote to domain controller
    D-->>D: reboot
    Note over D: a domain controller: logons are checked<br/>against AD, the local vagrant account is gone
    A->>D: every later play, as Administrator (NTLM): the same<br/>name is now the domain admin, with the same password
    A->>D: mgmt_hardening, the last step: rotate it to<br/>the random lab management password
```

If the run fails around `ad-estructura.yml` with an auth/connection error on DC01,
this is the spot. Checks:

```bash
# Is DC01 reachable as the domain Administrator after the promo?
vagrant ssh gw01 -c "cd /vagrant && ansible -i ansible/deploy/inventory/vagrant.yml dc01 -m ansible.windows.win_whoami"
```
- If it fails **before** the promo too: WinRM isn't wired (see §6).
- If it fails **only after** the promo: the bare-`Administrator` NTLM assumption or
  the box's Administrator password needs adjusting. Options, in order of ease:
  1. Set `domain_admin_password` in `group_vars/all.yml` to the box's real built-in
     Administrator password (if the prep play's reset didn't take).
  2. In `host_vars/dc01.yml`, change `ansible_user` to the UPN form
     `Administrator@corp.purplelab.internal` (NTLM also accepts the UPN post-promo).

---

## 6. Troubleshooting

**Windows hosts unreachable (WinRM).** GW01 reaches them on their lab IP, port 5985
(HTTP, basic auth with the box's `vagrant` account; DC01 as `Administrator`/NTLM —
see §5). Before the domain join the Windows firewall puts the lab adapter in the
*Public* profile, whose WinRM rule only allows the local subnet: GW01 is on that
subnet, so it works. Check from GW01:
```bash
vagrant ssh gw01 -c "cd /vagrant && ansible -i ansible/deploy/inventory/vagrant.yml windows -m ansible.windows.win_ping"
```

**DC registers its NAT address in DNS.** Every VM has a Vagrant NAT adapter
(10.0.2.15 on VirtualBox). `dominio.yml` (and `dc02.yml`) end with a task that stops the DC from
registering it (and IPv6) and keeps only the lab IP (`lab_ip` in host_vars) in the
zone. Without it, WS01's join fails with "user name or password is incorrect"
(it authenticates against itself).

**Promo reboot timing.** `dominio.yml` uses `microsoft.ad.domain: reboot: true`, which
reboots DC01 and waits. If it times out, re-run `./lab.sh provision` — the
play is idempotent and resumes.

**WS01 won't join the domain.** It needs to reach DC01 and resolve the domain.
`win_lab_routing` adds the route to `10.10.10.0/24` and `unir-dominio.yml` points its
DNS at DC01. Verify on WS01: `nltest /dsgetdc:corp.purplelab.internal`.

**WEB01's backup job can't reach FS01 (`verify`: "scheduled job reaches FS01").** The
job runs every 2 minutes as root and pushes to `//10.10.10.30/HostingBackups` by
IP, so no WEB01 DNS is needed. Read its log and test the share by hand:
```bash
vagrant ssh web01 -c "sudo tail -5 /var/log/ptl-tenant-backup.log; nc -vz 10.10.10.30 445"
vagrant ssh web01 -c "sudo smbclient //10.10.10.30/HostingBackups -A /root/.smbcredentials -m SMB3 -c ls"
```
If 445 fails, check WEB01's route (`ip route get 10.10.10.30` → via `10.10.50.1`) and
GW01 forwarding; if the login fails, re-run `./lab.sh provision` (it re-sets
svc-webbackup's password and the credentials file from the same lab secret).

**Scoreboard unreachable from Kali.** GW01 runs it in Docker; the firewall accepts the
Docker bridge (`172.16.0.0/12`) and the `nftables`→`docker` boot order keeps the DNAT
after a reboot. Check on GW01: `sudo docker ps` and `sudo nft list ruleset`.

**Portal unreachable from Kali after a reboot, but the scoreboard works.** The
scoreboard is a container local to GW01; the portal is the edge→WEB01 DNAT, which also
needs WEB01's **return route** to the edge: without it `rp_filter` drops the forwarded
SYN. WEB01's routes through GW01 (the edge, and the domain's networks for the pivot) used
to be lost at every start of the lab (see lessons learned). systemd-networkd now adds
them itself with the lab NIC's address, a timer puts back any that goes missing within a
minute, and `lab verify` checks them ("WEB01 routes the lab networks through GW01"). A lab
built before that gets it with `lab provision`; to put the routes back right now:
```bash
vagrant ssh web01 -c "sudo systemctl restart ptl-lab-routes; ip -4 route"
```
To see where the packet dies, on GW01 run
`sudo tcpdump -ni any 'tcp port 80 and host 10.10.50.10'` while curling from Kali: a SYN
leaving toward `10.10.50.10:80` with no reply is the return route. The portal is
**HTTP-only** — browse `http://10.50.0.1/` (it jumps to `http://tenant0.lab/`, which has to
be in Kali's `/etc/hosts`); a browser that forces HTTPS hits the `:443` reject.

**Portal serves the wrong app at the bare IP.** The nginx proxy redirects the bare IP to
the provider's portal, `http://tenant0.lab/`. A proxy left running from an older build (one
that still had the retired internal tools) keeps its in-memory config, because `docker compose up`
doesn't recreate a container when only its bind-mounted `default.conf` changed.
`web01_deploy` now force-recreates the proxy on provision; to fix a running lab by hand:
```bash
vagrant ssh web01 -c "cd /opt/purplelab/web && sudo docker compose restart proxy"
```

**Flags don't match the scoreboard.** The `flags` role generates one set per run and
pushes the same `ctf_flags` to every host; `soluciones/flags.txt` is the source of
truth. The set is saved in `.vagrant/ptl/flags.json`, so any run of the same lab reuses
it. If WEB01 and the scoreboard still disagree (a lab built before the set was saved, or
`flags.json` deleted by hand), re-run the whole `site.yml` once so both share one set.

---

## 7. Teardown and snapshots

```bash
./lab.sh stop                # vagrant halt
./lab.sh snapshot            # halt + vagrant snapshot save -f clean + start again
./lab.sh reset               # vagrant snapshot restore --no-provision clean
./lab.sh destroy             # vagrant destroy -f (asks first)
```

For day-to-day resets, snapshot right after a clean provision and restore instead of
re-running `vagrant up`.

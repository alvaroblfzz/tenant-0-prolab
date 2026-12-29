# Getting started — install, bring up and play Tenant 0 (lite)

*[Versión en español](getting-started.es.md)*

This guide takes you from a clean computer to playing the full attack chain.
**Only VirtualBox (or VMware) and Vagrant are installed on your
computer**; everything else (Ansible included) is installed and runs inside the
lab. A **double-click** (or one command) is enough, and the scripts tell you what is happening and
what to do if something fails.

> ⚠️ Tenant 0 is **vulnerable by design**. Run it only on your own computer, on
> the isolated virtual networks it creates. Never expose its VMs to the Internet
> or to a shared network.

**Time:** about 10 minutes of your time plus 1–3 hours of unattended download
and configuration (the first time).

---

## Contents

1. [What you are going to build](#1-what-you-are-going-to-build)
2. [Will my computer do?](#2-will-my-computer-do)
3. [Quick path (one step)](#3-quick-path-one-step)
4. [What each step does](#4-what-each-step-does)
5. [Check that everything works](#5-check-that-everything-works)
6. [Set up your attacker (Kali)](#6-set-up-your-attacker-kali)
7. [Play](#7-play)
8. [Daily use: stop, resume, reset](#8-daily-use-stop-resume-reset)
9. [If something fails](#9-if-something-fails)
10. [Manual install (no scripts)](#10-manual-install-no-scripts)
11. [For contributors](#11-for-contributors)
12. [FAQ](#12-faq)

---

## 1. What you are going to build

Five virtual machines on isolated networks that form a small company: an Active
Directory domain, a file server, a web server with containers, a workstation and
a firewall.

![Tenant 0 network map: every machine of the lab, by network](img/network-map.svg)

The map shows the lab the way the scoreboard does, machine by machine: the web server
runs several of them as containers, and the dashed ones exist only in the extended
profile. In the default profile, lite, that is five VMs:

```
                 YOU (Kali)  10.50.0.100
                      │  edge 10.50.0.0/24
                 ┌────┴────┐
                 │  GW01   │  router + firewall + scoreboard (:8090)
                 └┬──┬──┬──┘
     dmz          │  │  │
  10.10.50.0/24 ──┘  │  └── users 10.10.20.0/24
     WEB01           │        WS01 (Windows 10)
   servers           │
  10.10.10.0/24 ─────┘
     DC01 (domain controller)
     FS01 (file server)
```

| VM | What it is | IP | RAM |
|---|---|---|---|
| `gw01` | Router/firewall (nftables), flag scoreboard, and the "brain" that configures the lab | `.1` on every network | 2 GB |
| `web01` | Ubuntu + Docker: the shared-hosting node (client sites, the provider's site, a tenant database) | `10.10.50.10` | 4 GB |
| `dc01` | Windows Server, domain `corp.purplelab.internal` | `10.10.10.10` | 4 GB |
| `ws01` | Windows 10 employee workstation, joined to the domain | `10.10.20.101` | 4 GB |
| `fs01` | Windows Server file server (deployment and backup shares), joined to the domain | `10.10.10.30` | 3 GB |

As the player you only get in through the web (GW01 forwards ports 80 and 3000
to WEB01). Everything else is reached by pivoting. There are **13 objectives** with
flags that are **random for every deployment**.

---

## 2. Will my computer do?

| | Minimum | Recommended |
|---|---|---|
| CPU | x86-64 (Intel/AMD), 4 cores, virtualization enabled | 8+ cores |
| RAM | 22 GB (17 GB go to the VMs) | 32 GB (room for your Kali) |
| Free disk | 105 GB the first time (25 GB of downloads + ~80 GB for the lab) | 140 GB on an SSD |
| Internet | Needed the first time (~25 GB of downloads) | |
| OS | Windows 10/11, Linux (Ubuntu/Debian or others), macOS Intel | |

**Not supported:** Macs with Apple Silicon (M1–M4). The Windows VMs are x86-64.

You don't need to check this by hand: `check` does it and tells you what is missing.

---

## 3. Quick path (one step)

One command, `install`, runs four steps in a row. Each of them can also be run on its
own, and all of them can be repeated: what is already done is skipped.

```mermaid
flowchart LR
  S["<b>setup</b><br/>installs VirtualBox<br/>and Vagrant"] --> C["<b>check</b><br/>is this computer<br/>up to it?"]
  C --> U["<b>up</b><br/>downloads the images,<br/>builds and configures<br/>the five VMs"]
  U --> V["<b>verify</b><br/>checks every<br/>layer of the lab"]
  V --> P(["<b>Ready</b><br/>plug in your Kali<br/>and play"])
```

### Windows: double-click

1. Download the lab: on GitHub, **Code → Download ZIP**, and unzip it (for example
   to `C:\tenant0`).
2. Open the folder and **double-click `INSTALL.cmd`**.

That's all. A window opens that:

1. installs VirtualBox and Vagrant if you don't have them (Windows asks for
   administrator rights: click **Yes**);
2. checks that your PC is up to it and, if something is missing, tells you what to do;
3. downloads and builds the lab (1–3 hours the first time, hands-off): first the
   three VM images, and only then the VMs, one after another;
4. checks that everything works and explains how to play.

Keep that window open until it finishes: closing it stops the build. If it stops for
some reason (for example, not enough disk), fix it and double-click again: it carries
on where it left off.

> If Windows shows *"Windows protected your PC"* when opening `INSTALL.cmd` (it
> happens with files downloaded from the Internet), click **More info → Run anyway**.

**From the command line** (the same, in PowerShell inside the folder):

```powershell
.\lab.cmd install   # everything in one step
.\lab.cmd info      # how to connect and play (whenever you want to see it again)
```

(`lab.cmd` and `lab.ps1` take the same commands; `lab.cmd` works even when
PowerShell blocks scripts, which is the default on a new PC.)

### Linux or macOS (Intel)

```bash
./lab.sh install     # installs VirtualBox and Vagrant, builds the lab and checks it
./lab.sh info        # how to connect and play
```

### Using VMware instead of VirtualBox

VirtualBox is the default and the option tested the most. If you already use VMware
Workstation, the lab can run on it too, on **Windows and Linux**. Same machines, same
objectives.

> The lite lab has been built from scratch on VMware (Windows 11, Workstation 26) and
> played there from the first scan to the last flag. On a Linux host it has not been
> built yet: if something fails, please open an issue with the log from `logs/`.

1. Install **VMware Workstation Pro**, any version from 17.5 on (free, from Broadcom's
   site, which asks for an account).
2. Windows: double-click **`INSTALL-VMWARE.cmd`**. Linux: `./lab.sh install vmware`.
   It installs Vagrant and the two pieces it needs to drive VMware (the *Vagrant VMware
   Utility* and a plugin, both free), then builds and checks the lab as usual.

From then on every command is the same: the lab remembers it is on VMware. Good to know:

- **One hypervisor per folder.** To move a lab from one to the other, run `destroy` first
  or unzip a second copy.
- **The scoreboard has another address from your computer**: not `127.0.0.1` but GW01's
  own, which `info` shows. From Kali it is the same as always.
- **VMware updates are fine.** If Vagrant loses sight of VMware after one, `up` and `start`
  notice and fix it (Windows asks for permission).
- **Don't run it with the VirtualBox lab on** at the same time: neither has RAM to spare.
- **The lab's machines are not in VMware's library.** Vagrant keeps them inside the lab
  folder and runs them in the background, with no window. `status` lists them.

### All the commands

On Windows type `.\lab.ps1 <command>`; on Linux/macOS, `./lab.sh <command>`.

| Command | What for |
|---|---|
| `install` | Everything in one step: `setup` + `up` + `verify` (what `INSTALL.cmd` does) |
| `setup` | Installs VirtualBox and Vagrant (`setup vmware`: Vagrant's VMware support). Safe to repeat |
| `check` | Checks this computer is ready. Changes nothing |
| `up` | Creates and configures the lab. If it fails, explains why; run it again and it carries on: it creates the machines that are missing and repeats the configuration until it has finished once |
| `verify` | Checks every layer works |
| `info` | Addresses, how to connect Kali, credentials |
| `kali "<VM>"` | Plugs your Kali VM into the lab network |
| `snapshot` / `reset` | Save the clean state / go back to it |
| `stop` / `start` / `status` | Power off, power on, see what is running |
| `provision` | Re-runs the configuration (safe to repeat) |
| `diagnose <log>` | Explains a failure from its log (`logs/`) |
| `destroy` | Deletes the lab VMs (asks first) |

---

## 4. What each step does

### `setup`

Installs the only things the lab needs on your computer:

| Tool | Why | Version tested |
|---|---|---|
| **VirtualBox** | Runs the VMs | 7.2.22 |
| **Vagrant** | Creates the VMs and their networks from the `Vagrantfile` | 2.4.9 |

On Windows it uses `winget`; on Ubuntu/Debian, Oracle's and HashiCorp's official
repositories; on macOS, Homebrew. If VirtualBox has broken (`<inaccessible>`) VMs,
it offers to remove them from the list without deleting their files (Vagrant
crashes on them).

With `setup vmware` it doesn't touch VirtualBox: it installs Vagrant, the Vagrant VMware
Utility 1.0.24 and the `vagrant-vmware-desktop` plugin. VMware Workstation itself is
yours to install. With Workstation 26H1 or newer on Windows it also copies a few VMware
settings to the part of the registry where that utility looks for them; without that,
Vagrant says VMware is not installed.

**What about Ansible?** Your computer doesn't need it. GW01, which is plugged into
every lab network, becomes the controller: it installs Ansible inside itself and
configures the other machines from there. That is why Windows **doesn't need
WSL**.

### `check`

Checks RAM, disk, virtualization, VirtualBox, Vagrant, broken VMs and Internet.
Every `[X]` comes with a `->` line that says exactly how to fix it:

```
> Hardware
  [OK] x86-64 CPU
  [OK] RAM: 62 GB (need 22)
  [OK] Free disk on C: 130 GB (need 105)
  [OK] Hardware virtualization enabled
> Tools
  [OK] VirtualBox 7.2.22
  [OK] No broken VMs registered in VirtualBox
  [OK] Vagrant 2.4.9
  [OK] All good: this PC is ready for Tenant 0.
```

> **Windows with Hyper-V active** (WSL2, Docker Desktop, Windows Sandbox or
> virtualization-based security turn it on): VirtualBox works, but slower. `check`
> warns you and the lab adapts itself (1 vCPU per VM, longer boot timeouts,
> settings for the Windows VMs). For full speed, if you don't need WSL2/Docker,
> turn it off: `bcdedit /set hypervisorlaunchtype off` (as administrator) and
> restart (`auto` turns it back on).

### `up`

It runs `check` first and stops before starting if anything is missing. Then:

1. **Downloads the boxes** (first time only): Ubuntu (~0.6 GB), Windows Server
   (~12 GB), Windows 10 (~10 GB).
2. **Creates the VMs** as *linked clones* of those boxes (seconds, little disk) and
   boots them: `web01` → `dc01` → `ws01` → `fs01` → `gw01`.
3. **GW01 becomes the controller**: it installs Ansible and what it needs (lines
   starting with `[controller]`).
4. **Ansible configures everything** from GW01, layer by layer: routing and
   firewall → DC01 gets its name and is promoted to domain controller → company
   users and groups → WS01 and FS01 join the domain → containers and scoreboard →
   vulnerabilities.

Who does what, in order. Your computer only creates the VMs; from then on GW01
configures the lab from the inside:

```mermaid
sequenceDiagram
    autonumber
    participant PC as Your computer<br/>(lab up, Vagrant)
    participant GW as GW01<br/>(the controller)
    participant VM as WEB01, DC01,<br/>WS01, FS01
    Note over PC: check, then download the three<br/>VM images (first time only)
    PC->>VM: create and boot, one after another
    PC->>GW: create and boot GW01, the last one
    PC->>GW: install Ansible inside GW01
    GW->>VM: routing and firewall
    GW->>VM: DC01 becomes the domain controller
    GW->>VM: company users, groups, service accounts
    GW->>VM: WS01 and FS01 join the domain
    GW->>VM: web containers (and the scoreboard on GW01)
    GW->>VM: the vulnerabilities and this lab's flags
    GW->>VM: management accounts get random passwords
    GW-->>PC: Tenant 0 is up
```

You can leave it alone. Everything is saved to `logs/up-<date>.log`. The warnings
about IPs ending in `.1` are expected (GW01 is the lab's router).

**When it finishes well**, you'll see `Tenant 0 is up` and the `info` summary.

**If it stops halfway**, you'll see something like:

```
> What went wrong
  [X]  A VM did not finish booting in time
         -> Run: .\lab.ps1 check
         -> Very slow PC? Give boot even more time: set PTL_BOOT_TIMEOUT=2700 and run: .\lab.ps1 up

       Full log: C:\...\logs\up-20261213-151200.log
       Nothing is lost: fix the cause and run the same command again - finished steps are skipped.
```

Do what the arrows say and run `up` again: it doesn't start over.

**Bigger lab:** the `extended` profile (adds DC02, WS02, MSSQL01 and BKP01; ~38 GB
of RAM): `$env:PROFILE='extended'; .\lab.ps1 up` on Windows,
`PROFILE=extended ./lab.sh up` on Linux/macOS. It is experimental: these four machines
have not been through a complete live build yet.

---

## 5. Check that everything works

```
.\lab.ps1 verify     (Windows)        ./lab.sh verify     (Linux/macOS)
```

```
== Checking every layer ==
  ✔ dc01 reachable from the controller
  ✔ fs01 reachable from the controller
  ✔ gw01 reachable from the controller
  ✔ web01 reachable from the controller
  ✔ ws01 reachable from the controller
  ✔ GW01 firewall (nftables) loaded
  ✔ Scoreboard running on GW01
  ✔ Scoreboard can read this deployment's flag key (as www-data)
  ✔ Web containers on WEB01: 7 up (expected 7)
  ✔ WEB01 answers by name, and the bare IP redirects
  ✔ WEB01 routes the lab networks through GW01
  ✔ WEB01 answers the players' network (10.50.0.0/24)
  ✔ Foothold flag (obj-03) well formed in the Aether container
  ✔ Repo/flags NOT shared into WEB01
  ✔ SSH password logins disabled on the Linux VMs
  ✔ Windows VMs refuse the factory password 'vagrant'
  ✔ Windows members do not share the domain management password
  ✔ VMs isolated from each other on VMware's NAT network
  ✔ Domain corp.purplelab.internal on DC01
  ✔ Domain controller named DC01
  ✔ WS01 joined to the domain
  ✔ Domain DNS answers only the lab IP (10.10.10.10)
  ✔ FS01 joined to the domain
  ✔ FS01 shares Deploy and HostingBackups published
  ✔ WEB01 tenant backup job scheduled (root cron)
  ✔ WEB01 backup job reaches FS01 as svc-webbackup

  ✔ Everything works. Next: lab info
```

That is the whole output of a healthy lab, taken from a VMware build: 26 checks, under two
minutes. On VirtualBox there are 25: the line about VMware's NAT network is not there. A
check that fails is shown with a `✘` and, under it, what to do about it.

If it is all green, **save a snapshot now** (`snapshot`), so you can get back to
this clean state in minutes with `reset`.

---

## 6. Set up your attacker (Kali)

The lab doesn't ship an attacker machine: you bring your own Kali. It sits on a
network of its own with GW01, the lab's firewall, and that network is all it sees:

```mermaid
flowchart LR
  K["<b>Your Kali VM</b><br/>10.50.0.100/24<br/>gateway 10.50.0.1"]
  G["<b>GW01</b> · 10.50.0.1<br/>ports 80 and 3000:<br/>the web server<br/>port 8090: the scoreboard"]
  R["<b>The rest of the lab</b><br/>reached only<br/>by pivoting"]
  K -- "network ptl_edge<br/>internal, no Internet" --- G
  G -- "firewall" --- R
```

1. Download the **Kali image** for VirtualBox or VMware from kali.org and open it
   (double-click the `.vbox` or the `.vmx`). While it still has Internet:
   - bring its tools up to date (`sudo apt update && sudo apt full-upgrade`): the domain
     is a Windows Server 2025 and older versions of the Active Directory tools fail
     against it (see [Play](#7-play));
   - install the usual wordlists, `sudo apt install seclists` (without them, the ones in
     `/usr/share/wordlists/dirb/` are enough for this lab);
   - download any Windows tool you plan to upload, such as `RunasCs.exe`;
   - if you will crack hashes inside the VM, give hashcat a CPU runtime:
     `sudo apt install -y pocl-opencl-icd` (a VM has no GPU, and hashcat stops with
     `missing OpenCL/CUDA runtime` without one).
2. With Kali **powered off**, plug it into the lab network:
   ```
   .\lab.ps1 kali "Kali Linux"        ./lab.sh kali "Kali Linux"
   ```
   (use your VM's exact name; `kali` with no name lists your VMs).
   *By hand:* VirtualBox → Kali → Settings → Network → Adapter 1 →
   *Attached to:* **Internal Network**, *Name:* type **`ptl_edge`**.

   *On VMware:* the same command, with the VMware window **closed** (if it is open it
   overwrites the change). If your Kali isn't listed, give the path of its `.vmx`.
   By hand: Kali → Settings → Network Adapter → **LAN segment** → `ptl_edge`.
3. Start Kali and give it an IP, in a terminal:
   ```bash
   sudo nmcli con add type ethernet ifname eth0 con-name ptl \
     ipv4.method manual ipv4.addresses 10.50.0.100/24 ipv4.gateway 10.50.0.1
   sudo nmcli con up ptl
   ```
4. Check it:
   ```bash
   ping -c 2 10.50.0.1                                          # GW01 answers
   curl -s -o /dev/null -w '%{http_code}\n' http://10.50.0.1/   # 302 (the web server answers)
   ```

> On this network Kali has no Internet access, on purpose. If you need to install
> something, add a second NAT adapter for a moment and remove it before playing.

---

## 7. Play

**Starting point:** a company's web server, **http://10.50.0.1/**, seen from the
Internet (your Kali). That network has no DNS: when the server sends you to a name, point
it at `10.50.0.1` in Kali's `/etc/hosts`. **Goal:** become Domain Admin.

**Scoreboard:** **http://10.50.0.1:8090/** from Kali (or http://127.0.0.1:8090/
from your computer; on VMware, the address `info` shows). Paste every flag you find there: it shows the 13 objectives
(17 in the extended profile) in 7 phases and keeps your progress in your browser.

**Rules:**

- The whole lab is in scope except GW01 (scoreboard and controller): it is
  infrastructure, not a target. GW01 refuses SSH from the Kali network.
- Don't look at `soluciones/`, `.vagrant/ptl/`, the Ansible roles or
  `docs/scenarios.md`: they contain the answers, this deployment's flags and its
  passwords.
- Nobody else uses the lab: no one browses the sites or opens a link, so client-side
  attacks (XSS, phishing) get you nothing. Guessing passwords doesn't either: every
  credential is found, and the domain locks an account after a few bad logons.
- Every flag has its own path. Once you control the domain you could reach any file
  by force (taking ownership, rewriting its permissions, reading it with backup
  rights); a flag taken that way doesn't count. That matters for the last one: it is
  opened with the technique of its phase, persistence.

**If you get stuck,** the phases go in this order: the client sites → the shared
hosting (root on the web server and a first domain user) → into the domain (a file
share, then the workstation) → the workstation (another user, then SYSTEM) → the
second pivot (a Kerberos attack, then a second server) → domain control (an ACL
chain) → persistence. Each objective on the scoreboard has a hint you can open.

**Bring current tools.** The domain runs on **Windows Server 2025** with its defaults,
like a domain built today, and two of them catch out older tooling:

- The domain controller **requires LDAP signing**. A tool that binds over plain LDAP
  without signing fails with `strongerAuthRequired`: update it or use another one.
  NetExec, `bloodyAD`, Impacket's own LDAP client (0.13 or newer) and
  `bloodhound-python` 1.9 or newer sign. There is no LDAPS in the lite profile.
- Kerberos service tickets come back **AES-encrypted**, not RC4. hashcat has a mode
  for each ticket type: read the hash's prefix before choosing one.

Two more things, seen when the lab was played through from a fresh Kali:

- Kali's packages name two tools in lower case, `bloodyad` and `certipy-ad`. Installed
  with `pip` they are `bloodyAD` and `certipy`.
- proxychains ships with `proxy_dns` on. Through a SOCKS tunnel that makes a tool that
  looks for the Kerberos KDC by the realm's name get a made-up address
  (`Connection error (<REALM>:88)`). Give the tool the domain controller's address
  (Impacket's `-dc-ip`), or comment `proxy_dns` out in `/etc/proxychains4.conf` and
  keep the names you need in `/etc/hosts`. Either one is enough.

**Organizers:** this deployment's flags are in `soluciones/flags.txt`, and its
passwords in `.vagrant/ptl/` (both git-ignored). Never share either with players.

- Every domain and service password is **random per lab**; none is written in the
  repo, so reading the source doesn't open the domain.
- At the end of the first `vagrant up` the Windows management accounts (`vagrant`
  and `Administrator`) switch to random passwords: the domain ones (on the DCs) to
  the **lab management password** in `.vagrant/ptl/mgmt-password`, and each
  workstation or member server to **its own** in `.vagrant/ptl/mgmt-password-<vm>`.
  Linux SSH accepts keys only. `vagrant ssh` and the `lab.sh` commands keep working;
  to log in to a Windows VM by hand, use the file for that VM.
- Every `provision` resets the web stack to a clean state (fresh databases). The flags
  and the passwords stay the same: a lab keeps its own until `destroy`.

---

## 8. Daily use: stop, resume, reset

```mermaid
flowchart LR
  I(["<b>install</b>"]) --> R["<b>Lab running</b><br/>snapshot: a save point<br/>reset: back to it"]
  R -- "stop" --> O["<b>Lab powered off</b><br/>everything is kept"]
  O -- "start" --> R
  R -- "destroy" --> D(["<b>Lab deleted</b><br/>the downloaded<br/>images stay"])
```

| I want to… | Command |
|---|---|
| Power the lab off (keeps everything) | `stop` |
| Power it on again | `start` |
| Save the clean state | `snapshot` |
| Go back to the clean state | `reset` |
| See what is running | `status` |
| Bring the lab up to a newer version of this repository | `stop`, put the new files over the old ones (keep the hidden `.vagrant` folder: it is the lab), then `start`, `provision`, `verify` and `snapshot`. Nothing is rebuilt, and the flags and passwords stay the same |
| New game with new flags | `destroy`, then `up` |
| Delete it all | `destroy` (downloaded boxes are kept) |

---

## 9. If something fails

1. **Read what the script says.** `up` and `provision` explain the failure
   and the fix. For an older log: `diagnose logs/<file>.log`.
2. **Run `check`.** Many failures are about the environment, and it shows them
   with their fix.
3. **Run the same command again.** Everything is repeatable and continues where
   it stopped.

Known failures and what to do:

| Symptom | Cause | Fix |
|---|---|---|
| `E_ACCESSDENIED` while creating a VM | Broken `<inaccessible>` VM in VirtualBox | `check` names it; `setup` offers to remove it from the list (files are kept) |
| `... is not yet ready for SSH`, on VMware | For half an hour after a VM changes its name, Vagrant's VMware utility has no address for it. The lab then reads the address itself, so this should not stop a build | Check that your copy of the lab is the latest. If it is, wait 30 minutes, run `up` again and open an issue with the log |
| `SSH connection was reset` | A VM that was running stopped answering. If it was only busy, the build tries again on its own. If its disk broke (the computer's own disk gave it no answer for half a minute, for example while something big was downloading or copying), it never answers again | Run `up` again. If it stops at the same VM: `vagrant destroy -f <vm>`, then `up`, and keep big downloads and copies off that disk meanwhile |
| `Timed out while waiting for the machine to boot` | Very slow computer (the default margin is already 1800 s with Hyper-V, 1200 s without) | More time: `PTL_BOOT_TIMEOUT=2700`, then `up` again |
| `UNREACHABLE … No route to host` on a Windows VM, or a Windows VM whose screen never changes | With Hyper-V active a Windows VM can hang from the inside (VirtualBox still says *running*) | The watchdog restarts it for you during `up`/`provision` (see `logs\watchdog-*.log`, line `RESET`); if you stopped it, run `lab watch` in a second window and then `lab provision`. Last resort: VirtualBox > Machine > Reset |
| `VT-x is not available` / `AMD-V is disabled` | Virtualization off, or another hypervisor (KVM, VMware) in use | Enable it in the BIOS / close the other hypervisor |
| `An error occurred while downloading` | Internet | Run `up` again: the download resumes |
| `could not be resolved` | Temporary DNS hiccup | Run the command again |
| `Ansible failed to complete successfully` | A configuration step failed | The first `fatal:` line says where; `provision` almost always fixes it |
| A step shows nothing for over 40 minutes | A VM is **Paused** in VirtualBox: the disk is full | Free space, resume the VM (VirtualBox → Machine → Pause), the step carries on. `check` detects it |
| VMware: `Failed to connect the Vagrant VMware Utility service` | Vagrant's service for VMware is missing or stopped | `setup vmware`; already installed: `Start-Service VagrantVMware` as administrator (Linux: `sudo systemctl start vagrant-vmware-utility`) |
| VMware: `An error was encountered while generating the current list of available VMware adapters` | Vagrant asks VMware for its networks through a small VMware service that is started on demand, and this time it stopped right after starting. Seen once, on a healthy lab | Run the same command again: nothing in the lab has changed (`up` and `provision` repeat it by themselves). If it stops there again, restart Vagrant's VMware service as administrator (`Restart-Service VagrantVMware`; Linux: `sudo systemctl restart vagrant-vmware-utility`) |
| VMware: `check` says Vagrant does not see your Workstation yet | VMware was installed or updated after `setup vmware` | `setup vmware` again |
| Kali can't reach `10.50.0.1` | Network set up wrong | Internal network (LAN segment on VMware) named exactly `ptl_edge`, IP `10.50.0.100/24`, `gw01` running |
| The browser jumps from `http://10.50.0.1/` to a name and can't find it | Normal: that network has no DNS | In Kali: `echo '10.50.0.1 <that name>' \| sudo tee -a /etc/hosts`, and type the name with `http://` in front |
| The portal hangs or won't open | The lab is **HTTP-only** (no 443); the browser forces `https` | Open `http://10.50.0.1/` explicitly, or in a private window |
| The portal (`http://10.50.0.1/`) won't load but the scoreboard (`:8090`) does | WEB01 has no route back to the edge (`lab verify` checks it) | It repairs itself within a minute. A lab built before that repair worked: `lab provision`, or right now `vagrant ssh web01 -c "sudo systemctl restart ptl-lab-routes"` |
| The portal serves a different app (e.g. an old internal tool) | The proxy kept the config from an older build | `provision` recreates it; by hand: `vagrant ssh web01 -c "cd /opt/purplelab/web && sudo docker compose restart proxy"` |

Variables for special cases (set them before `up`; on Windows
`$env:NAME='value'`):

| Variable | What for |
|---|---|
| `PTL_BOOT_TIMEOUT=2700` | Even more time to boot on very slow computers (default: 1800 s with Hyper-V, 1200 s without) |
| `PTL_CPUS=1` | Force 1 vCPU per VM |
| `PTL_PROVIDER=vmware` | Choose the hypervisor for one command (`virtualbox` or `vmware`) |
| `PTL_PARAVIRT=none` | Turn off paravirtualization on the Windows VMs |
| `PTL_LINUX_BOX=gusztavvargadr` | Use the other Ubuntu image for GW01 and WEB01 (or `bento`). The lab chooses by itself: `bento` until Vagrant Cloud closes on 31 December 2026, and wherever it is already downloaded |
| `PTL_PREFIX=PTL2` | Another VM/network name prefix (to keep two copies of the lab) |

If none of this helps, open an issue with the log from `logs/` and the output of
`check`.

---

## 10. Manual install (no scripts)

What the scripts do, in case you want to understand it or your system isn't
supported:

1. Install **VirtualBox 7.x** (virtualbox.org) and **Vagrant 2.4+**
   (developer.hashicorp.com/vagrant/install).
2. In the lab folder: `vagrant up`. That's all: it creates the VMs, makes GW01 the
   controller and configures the lab.
3. Re-run the configuration: `vagrant provision gw01 --provision-with controller,lab`.

---

## 11. For contributors

**Checks without VMs** (the same as the CI in `.github/workflows/`; they need
Python 3 and, for the Ansible ones, Ansible on your machine):

```bash
python3 -m venv .venv && . .venv/bin/activate && pip install pyyaml jinja2 -r ansible/requirements.txt
python3 tools/validate-deploy.py .                 # YAML + templates + flag matrix
python3 tools/tests/test-collections.py            # every module and option exists in the pinned Ansible
ruby tools/tests/test-vmware-lease.rb              # VMware: a VM is still found after its name changes
bash tools/tests/test-boxes-first.sh               # every VM image is fetched before the first VM (needs Vagrant; creates no VM)
bash tools/tests/test-host-ports.sh                # VirtualBox: no port of the lab listens beyond 127.0.0.1 (needs Vagrant; creates no VM)
for p in ansible/deploy/site.yml ansible/deploy/deploy.yml \
         ansible/vulns/vulns.yml packer/provision-web01.yml; do
  ansible-playbook --syntax-check "$p" || echo "FAIL $p"
done
cd packer && packer fmt -check -diff . && packer init . && packer validate . && cd ..   # optional
```

**How it is wired:**

- The `Vagrantfile` defines the machines, creates the internal networks,
  **generates the Ansible inventory** (`ansible/deploy/inventory/vagrant.yml`) and
  turns GW01 into the controller (`tools/controller-setup.sh` + the `ansible_local`
  provisioner).
- The repo folder is **shared only with GW01** (`/vagrant`); the other VMs can't see
  it, because it holds the flags and the passwords.
- The lab variables live in `ansible/deploy/inventory/group_vars` and `host_vars`,
  next to the inventory, so every playbook reads them.

| You want to change… | Look in |
|---|---|
| Which VMs exist, RAM/CPU, networks | `Vagrantfile` |
| The order of the layers | `ansible/deploy/site.yml` |
| Domain, users, groups, joins | `ansible/dominio.yml`, `ad-estructura.yml`, `unir-dominio.yml`, `ansible/vars/` |
| Deployment variables | `ansible/deploy/inventory/group_vars`, `host_vars` |
| A vulnerability (one role per scenario) | `ansible/vulns/roles/` |
| Web containers | `web/` + `ansible/deploy/roles/web01_deploy` |
| Scoreboard | `scoreboard/` + `ansible/deploy/roles/gw01_scoreboard` |
| Firewall | `ansible/deploy/roles/gw01_firewall` |
| Install and usage scripts | `lab.sh`, `lab.ps1`, `tools/` |

**Fast loop on a running lab** (changes in the folder show up inside GW01
instantly):

```bash
./lab.sh provision                         # everything (idempotent)
vagrant ssh gw01                           # log into the controller and run by hand:
cd /vagrant
ansible-playbook -i ansible/deploy/inventory/vagrant.yml ansible/deploy/site.yml --limit web01
exit
./lab.sh verify
```

> The flags are generated once per lab and kept in `.vagrant/ptl/flags.json`, so a
> single play can be applied again on its own and the web, the domain and the
> scoreboard still agree. Only `destroy` gives a new set.

Before a pull request: the static checks and, if you touched roles, `destroy` +
`up` + `verify` all green.

---

## 12. FAQ

**Do I need WSL, Python or Ansible on Windows?** No. Only VirtualBox and Vagrant.

**Does it work from WSL?** No: use `.\lab.cmd` from PowerShell. WSL is Linux inside
Windows and can't run VirtualBox's VMs itself; if you run `./lab.sh` inside WSL, it
tells you so and points you to `lab.cmd`. Having WSL installed is fine (it only makes
VirtualBox somewhat slower, see section 4).

**Can I use VMware instead of VirtualBox?** Yes, on Windows and Linux: see
[Using VMware](#using-vmware-instead-of-virtualbox).

**Why is it slow on my Windows?** Hyper-V is probably on (WSL2, Docker Desktop…).
`check` detects it and the lab adapts, but it is slower. See the note in section 4.

**What about Windows licenses?** The boxes use Microsoft's evaluation editions,
valid for training and testing. They expire after a while; `destroy` + `up` gives
you fresh ones.

**How much disk does it use?** Measured on a real run: ~22 GB of downloaded boxes,
~33 GB of base images VirtualBox makes from them (once; every VM is a thin clone of
them), ~25 GB of VMs after the configuration, plus a few GB per snapshot.
On VMware, also measured: ~35 GB of images and ~42 GB of VMs while they run (17 GB of
that are the files where VMware keeps each VM's memory, and they go when the lab stops).
If the disk fills up, VirtualBox **pauses** the VMs (nothing is lost): free some
space and they can carry on. `destroy` gives back everything except the boxes.

**Does it touch my home network?** No. The lab networks are VirtualBox internal
networks (LAN segments on VMware). Each VM also has a NAT adapter it uses to download
packages. On VirtualBox the only ports opened on your computer are on `127.0.0.1`, where
no other machine can reach them: the scoreboard (8090) and the ones Vagrant manages the
VMs through. On VMware nothing is opened: your computer reaches the VMs through VMware's
own NAT network.

**What does `setup` change on my computer?** It installs VirtualBox and Vagrant.
Nothing else. `setup vmware` installs Vagrant, its VMware service and its VMware plugin,
and with Workstation 26H1 or newer it copies a few VMware settings in the registry so that
Vagrant finds it.

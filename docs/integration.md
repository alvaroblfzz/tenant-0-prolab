# Integration / deployment (Vagrant phase)

How the pieces fit so that **one `vagrant up`** produces a fully flagged, running
challenge **with random flags per deployment**.

## Layers and order

Everything is orchestrated by **`ansible/deploy/site.yml`** (run from the repo
root so `ansible.cfg` — `roles_path` + inventory — is picked up):

1. **Routing + firewall** — `lab_routing` / `win_lab_routing` send the lab subnets
   via GW01; `gw01_firewall` (nftables) segments the networks and port-forwards
   WAN→WEB01 :80 (the client sites) and :3000 (the bank's Grafana, published
   directly) only; everything else is reached by pivoting.
2. **Healthy base** — the domain and services: `ansible/dominio.yml`,
   `ansible/ad-estructura.yml`, `ansible/unir-dominio.yml` (+ `dns-dc.yml` /
   `dc02.yml` in the ampliado profile).
3. **Container deployment** — the web stack + the scoreboard, flags injected:
   `ansible/deploy/deploy.yml`.
4. **Weaknesses** — one role per scenario: `ansible/vulns/vulns.yml`.
5. **Management hardening** — role `mgmt_hardening`, the last step: Linux SSH by key
   only; the domain management accounts (`CORP\Administrator` + `CORP\vagrant`)
   rotated to the random lab management password (`.vagrant/ptl/mgmt-password`) and
   each member's local `vagrant` + `Administrator` to a random password of its own
   (`.vagrant/ptl/mgmt-password-<vm>`, LAPS-style: no SAM hash is reusable on the DC
   or another member). Vagrant and later runs switch to them through the
   `hardened-<vm>` markers.

**Why deploy (3) before vulns (4):** the backup-hook weakness (`web01_backup_hook`)
hands the tenants' hook folder that `web01_deploy` copies to WEB01 to the tenant's
uid, and drops `www-data` from the `docker` group that Docker's install creates. The
AD weaknesses in vulns run after the base domain exists and FS01 has joined it.

The Vagrantfile makes GW01 (the **last** VM) the Ansible controller (`ansible_local`) with
`limit=all`, builds the inventory groups (`windows`/`linux`/`dcs`/`estaciones`/
`servidores`), and passes `profile`. The per-lab passwords and the per-host routing
live in `ansible/deploy/inventory/group_vars` + `ansible/deploy/inventory/host_vars`.

## Random flags, one set for the whole deployment

The `flags` role (shared via `roles_path`) generates the set **once** and pushes
the **same** `ctf_flags` dict to every host. Each scenario role then places its
own flag from `ctf_flags`; the resolved list is written for the organizer only to
`soluciones/flags.txt` (git-ignored).

```mermaid
flowchart LR
  F["<b>flags role</b><br/>one random set per lab,<br/>kept in .vagrant/ptl/flags.json"]
  F --> W["<b>WEB01</b><br/>containers: environment<br/>variables and templates"]
  F --> A["<b>DC01, FS01, WS01</b><br/>scenario roles: files,<br/>shares, secrets"]
  F --> S["<b>Scoreboard on GW01</b><br/>its key, never served:<br/>checks what players submit"]
  F --> O["<b>soluciones/flags.txt</b><br/>organizer only, git-ignored"]
```

The set is also saved to `.vagrant/ptl/flags.json`, next to the lab's passwords, and
every later run loads it from there. So a play applied on its own (`--limit gw01`, a
standalone `deploy.yml` or `vulns.yml`) plants the same flags the rest of the lab
already has. A flag that is missing from the file (a lab that goes from lite to
extended) is generated and added; the ones that exist never change. `lab destroy`
deletes the file, so the next lab gets a new set.

Within one run, `site.yml` imports both `deploy.yml` and `vulns.yml`, each with its own
`flags` play, and the second one reuses the set of the first (guard: `_flags_already`,
computed before the loop). For local testing without VMs, `tools/gen-flags.sh` is the
standalone twin: it writes `web/.env` + `scoreboard/flags.json` from one set.

## Flag matrix (objective → where it lives → how it's injected)

The chain is **one line**: each step hands over what the next one needs (see
`docs/scenarios.md` for the full map). The table follows that order.

| Obj | Scenario | Lives in | Injection | Status |
|---|---|---|---|---|
| obj-01 | KronoCapital bank · Grafana CVE-2021-43798 → panel | the "managed services" dashboard, shown after signing in with the admin password read from `grafana.ini` via the traversal; it lists the AetherIndustrial and Medisync monitoring logins | `replace` in web01_deploy on `kronocapital/grafana/dashboards/kronocapital-managed.json` from `ctf_flags.bank_grafana` | ✅ |
| obj-02 | Medisync health · report IDOR *(side)* | confidential report #4 (another patient) in `health-db.informes` | `FLAG_HEALTH_IDOR` env → medisync renders it on the report | ✅ |
| obj-03 | AetherIndustrial OT · diagnostics command injection → RCE (the single foothold) | `/var/www/foothold.flag` on the OT container (outside the docroot), read via the command injection | `FLAG_AETHER_CMDI` env → entrypoint writes the file | ✅ |
| obj-04 | Cross-tenant → co-hosted health DB *(side)* | `provider_exports` table in `health-db` (the Medisync app never reads it), reached from the OT tenant shell via the leaked `/opt/ptl-hosting/tenants.conf` | `replace` in web01_deploy on `medisync/health-db/init.sql` from `ctf_flags.xtenant` | ✅ |
| obj-05 | Tenant backup hook → root on WEB01 | `/root/flag.txt` on WEB01 (root-only, 0400), next to `/root/.smbcredentials` (svc-webbackup) | role `web01_backup_hook` from `ctf_flags.web01_root` | ✅ |
| obj-06 | FS01 Deploy share → unattend.xml | the "Build tag" comment of `\\FS01\Deploy\Unattend\WS01-unattend.xml` (readable by Domain Users), which also holds dortega's AutoLogon password | role `fs01_deploy_share` from `ctf_flags.fs01_share` (+ dortega's real password, base64) | ✅ |
| obj-07 | WS01 foothold (WinRM as dortega) | `C:\PurpleLab\foothold.txt` on WS01 | role `smbwinrm_access` from `ctf_flags.ws01_foothold`; dortega's password set by `smbwinrm_share` | ✅ |
| obj-08 | runas → jmolina-only folder | `C:\PurpleLab\Finance\budget-forecast-2026.txt` on **WS01**, NTFS = jmolina (+ SYSTEM / Administrators). jmolina is denied network logon to WS01; the password is in the GG_Helpdesk visit log | role `e09_runas` from `ctf_flags.e09_runas` | ✅ |
| obj-09 | jmolina's service right → SYSTEM on WS01 | `C:\PurpleLab\Admin\system.txt` (SYSTEM / Administrators only); the LSA secrets `_SC_PurpleLabInventory` (svc-inventory) and `_SC_PurpleLabMaintenance` (adm-dortega) | role `e10_lateral` from `ctf_flags.ws01_system` | ✅ |
| obj-10 | GenericWrite → targeted Kerberoast → admin on FS01 | `C:\PurpleLab\fs01.txt` on FS01 (admins only); svc-filesync is the only non-default local admin | role `fs01_admin_loot` from `ctf_flags.fs01_admin`; svc-filesync's weak password and PSO by `e17_targeted_roast` | ✅ |
| obj-11 | lromero AddSelf → GG_DirSync_Admins | `\\DC01\DirSync$\README.txt` (`C:\Shares\DirSync`), NTFS + share read for the group only | role `e18_dirsync_acl` from `ctf_flags.dc01_addself` (the group is emptied on every run) | ✅ |
| obj-12 | WriteDacl on the domain → DCSync | **no file**: the password of the disabled decoy `svc-legacysync`, stored with reversible encryption, so replication (DCSync) or an offline NTDS.dit shows it as `CLEARTEXT` | role `e13_dcsync` from `ctf_flags.e13_dcsync` (password re-set every run) | ✅ |
| obj-13 | Persistence (forged ticket) | `\\dc01\Vault$\persistence.txt` (`C:\PurpleLab\Vault`), NTFS read only for `<domain SID>-31337`, a group RID that does not exist (+ SYSTEM) | role `e14_persistence` from `ctf_flags.e14_persistencia` | ✅ |
| obj-14 | S4U constrained delegation *(ampliado)* | `C:\PurpleLab\delegation.txt` on DC01 (DA-only); svc-deploy is looted from WS02's LSA | roles `e11_loot` (ws02) + `e11_delegacion` from `ctf_flags.e11_delegacion` | ✅ |
| obj-15 | ACL → Backup Operators → SeBackup *(ampliado)* | LSA secret `_SC_PurpleLabBackupSvc` on DC01, recovered via `reg save HKLM\SECURITY` + `HKLM\SYSTEM` → offline secretsdump | role `e08_sebackup` from `ctf_flags.e08_sebackup` | ✅ |
| obj-16 | AD CS ESC1 *(ampliado)* | `C:\PurpleLab\adcs.txt` on DC02 (DA-only); the template is enrollable only by `GG_PKI_Enrollment` (adm-dortega) | role `e15_adcs_esc1` from `ctf_flags.e15_adcs` | ✅ |
| obj-17 | MSSQL01 foothold *(ampliado)* | `C:\PurpleLab\mssql.txt` on MSSQL01 (read via xp_cmdshell as the SQL service account); the login is svc-inventory | role `e16_mssql` from `ctf_flags.e16_mssql` | ✅ |

**All 13 lite objectives have a flag placed** (plus the four ampliado ones, obj-14 to
obj-17, rendered on the scoreboard only in that profile). Two web flags are injected
at deploy (`replace` on a mounted file): obj-01 into the bank **Grafana dashboard
JSON** (shown after sign-in) and obj-04 into the health tenant DB (the cross-tenant
`provider_exports` table). Every provisioning run recreates the web stack with fresh
anonymous volumes, so the databases always serve the current run's flags.

**Flags tied to the technique.** Each flag can only be read with the technique its
objective teaches:

- **obj-05** is root-only on the WEB01 host; `www-data` is not in the `docker` group
  and no container mounts the Docker socket, so the backup hook is the way up.
- **obj-06** needs a domain account on FS01's share: the first one the player holds
  is svc-webbackup, from obj-05.
- **obj-08** sits on WS01 in a folder whose NTFS ACL admits **only jmolina**, and
  jmolina has `SeDenyNetworkLogonRight` on WS01. The credential is useless from the
  Kali (SMB, WinRM); it only works as a local logon (`RunasCs`) from dortega's shell.
  The same identity is the only one allowed to reconfigure `PurpleLabUpdater`.
- **obj-09** is admin-only on WS01, and the LSA secrets it unlocks are the only
  source of svc-inventory.
- **obj-10** is admin-only on FS01. svc-filesync has no SPN until the player writes
  one with svc-inventory's GenericWrite; its password is a rockyou word, so the
  offline crack works (the ticket is AES256 on a Server 2025 KDC: hashcat mode
  19700), while the domain lockout policy (5 attempts / 30 min) keeps online
  guessing out.
- **obj-11** is readable only by GG_DirSync_Admins, which lromero has to join herself
  (AddSelf). Her password only exists in the AES-key credential file on FS01.
- **obj-12** has no file at all. The flag only appears in the cleartext section of a
  DCSync (or an offline NTDS.dit), which lromero can only run after using the group's
  WriteDacl to grant herself the replication rights.
- **obj-13** sits behind an ACL for a group that no account can join, so only a forged
  ticket (golden or diamond) whose PAC lists RID 31337 reads it through the ACL. A DC
  administrator can still re-ACL it, and a Backup Operator can read it with backup
  semantics (`robocopy /b`): no file on a DC is hidden from its admins. Both are
  loud privileged actions, not the lesson, so the player rules say this flag counts
  only when read with a forged ticket.

In **ampliado**, obj-14 (S4U) and obj-16 (ESC1) are **parallel routes** from
adm-dortega (obj-09) to administrator rights on a DC, and obj-15 follows obj-14's
account. Whichever route a player takes first already grants DC admin, so the other
routes' flags are technically reachable with admin tooling; the scoreboard asks for
each technique once. In **lite** the ampliado-only pieces (svc-deploy, pserrano's
Backup Operators membership, the deploy-agent service) are removed on every run, so
the lite line has no shortcut.

**Credentials: nothing that matters is printed in the repo.** The DC is reachable
from the first foothold (through the pivot), so in the Vagrant run every domain
password is a random per-lab value (`ansible.builtin.password` lookups in
`ansible/deploy/inventory/group_vars/all.yml`, persisted in `.vagrant/ptl/`, which is
git-ignored): employees, admins (adm-lromero is a Domain Admin), service accounts,
jmolina, dortega, lromero, svc-webbackup, svc-inventory, svc-deploy, adm-dortega,
pserrano and MSSQL's `sa`. The one deliberate exception is **svc-filesync**: its
password is a random pick from a list of 55 common rockyou words (role
`e17_targeted_roast`), because cracking it is the lesson. The web stack's own
secrets (the tenant database passwords) are random per lab too (`web01_deploy`
defaults, persisted in `.vagrant/ptl/web/`).
The management accounts (Windows `vagrant` + `Administrator`) are rotated at the end
of the run (domain ones to the lab management password, each member's local ones to
a password of its own), and Linux SSH accepts keys only (role `mgmt_hardening`). The
credentials the chain leaks on purpose are leaked **from the lab**, each by one step:

| Credential | Leaked by | Used for |
|---|---|---|
| AetherIndustrial operator (+ Medisync member) | obj-01 (Grafana panel) | obj-03 (obj-02) |
| Medisync DB | obj-04 (tenant manifest) | the cross-tenant dump |
| **svc-webbackup** (domain) | obj-05 (`/root/.smbcredentials` on WEB01) | authenticated recon, FS01's Deploy share (obj-06) |
| **dortega** (domain) | obj-06 (unattend.xml AutoLogon) | WinRM to WS01 (obj-07) |
| **jmolina** (domain) | obj-07 (GG_Helpdesk visit log on WS01) | runas (obj-08, obj-09) |
| **svc-inventory**, **adm-dortega** (domain) | obj-09 (LSA secrets as SYSTEM on WS01) | GenericWrite → obj-10 · ampliado: obj-14 / obj-16 / obj-17 |
| **svc-filesync** (domain) | obj-10 (targeted Kerberoast + crack) | admin on FS01 |
| **lromero** (domain) | obj-10 (DirSync credential file on FS01) | AddSelf (obj-11), WriteDacl → DCSync (obj-12) |

The web-tenant logins (Medisync, AetherIndustrial) are fixed lab content because they
only open the next web step, never the domain.

## What makes `vagrant up` unattended

The step-by-step is in **`docs/runbook-vagrant.md`**. Three parts of the build
would otherwise need a person, and the deploy layer handles them:

- **DC01 credential handoff (local → domain across the promo).** Promoting the
  first DC makes the box authenticate against AD, so the `vagrant` account the
  provisioner used stops working and later DC plays can't reconnect. `site.yml`
  now has a **prep play** that enables the built-in **Administrator** with
  `domain_admin_password` *before* the promo (while `vagrant` still works), and
  `ansible/deploy/inventory/host_vars/dc01.yml` reaches DC01 as that Administrator over
  **NTLM** — a bare `Administrator` resolves to the local admin before the promo
  and to the domain admin after it, so one login survives the switch.
- **WEB01 → FS01 by IP.** WEB01 has no AD resolver, so the backup job talks to
  `//10.10.10.30/HostingBackups` by IP with the `CORP` domain in its credentials file.
- **GW01 firewall vs. Docker.** GW01 runs the scoreboard in Docker, and the
  policy-drop forward chain would black-hole the container's build traffic and its
  DNAT'd inbound; the ruleset now accepts the Docker bridge (`172.16.0.0/12`), and
  a systemd drop-in orders `nftables` **before** `docker` so a reboot doesn't wipe
  Docker's DNAT.

## Extended profile (`ampliado`) modules

Implemented and statically checked, but not yet taken through a complete live
build in their current form. Each role guards itself: a failure is reported in the
final summary and does not stop the lite line.

- **WS02 → svc-deploy (obj-14, obj-15).** adm-dortega (obj-09) is a workstation
  admin; WS02's disabled deploy-agent service keeps svc-deploy as an LSA secret
  (role `e11_loot`). svc-deploy has S4U delegation to DC01 (`e11_delegacion`) and
  GenericAll over pserrano, a Backup Operator (`e08_sebackup`).
- **svc-inventory → MSSQL01 (obj-17, E16).** The inventory agent's account holds
  IMPERSONATE on `sa` on MSSQL01, so `EXECUTE AS LOGIN = 'sa'` → enable/run
  `xp_cmdshell` → RCE as the SQL service account → the obj-17 flag (no DA). Role
  `e16_mssql` (mssql01 play, ampliado only) installs SQL Server Express and wires the
  scenario; it is isolated in `block/rescue` (non-fatal). The first thing to check on
  a live build is `mssql_installer_url` (Microsoft rotates the download links).
- **DC02 + AD CS ESC1 (obj-16).** Role `e15_adcs_esc1`.
- BKP01 is built on its own STORAGE network and carries no objective yet.

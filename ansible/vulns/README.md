# ansible/vulns — the challenge weaknesses

This is the code that **builds** each scenario of the challenge (see
[../../docs/scenarios.md](../../docs/scenarios.md)).

**Always applied**: the challenge is vulnerable by design. **There are no
per-vulnerability toggles.** The only difference between deployments is the
**profile** (`lite`, or `ampliado`, which the player asks for as `extended`), which
changes resources and which extra machines/modules exist.

**One role per scenario.** The [`vulns.yml`](vulns.yml) playbook applies them on
the relevant machines. A role's name keeps the number of an earlier scenario list
(`e09`, `e10`…): the objective it builds today is the one in this table. The four
roles of the extended profile (obj-14 to obj-17) have not been through a live build
in the lab's current form.

| Role | Scenario | Machine(s) | Status |
|---|---|---|---|
| `flags`              | Generates the deployment's random flags | all | ✅ |
| `web01_backup_hook`  | obj-05: root cron runs each tenant's `pre-backup.sh`, which the tenant (www-data) can write → root on WEB01; `/root/.smbcredentials` = `svc-webbackup`, the first domain account (T1053.003, T1552.001) | web01 | ✅ |
| `fs01_deploy_share`  | obj-06: `\\FS01\Deploy` readable by Domain Users with a leftover `WS01-unattend.xml` (AutoLogon = dortega) + the HostingBackups share the backup job writes to (T1552.001) | fs01 | ✅ |
| `smbwinrm_share`     | Sets dortega's per-lab password (the one in the unattend file) and retires the old Systems/Finance$ shares | dc01 | ✅ |
| `smbwinrm_access`    | obj-07: `dortega` in Remote Management Users → WinRM, the only door to WS01 (T1021.006) | ws01 | ✅ |
| `e09_runas`          | obj-08: helpdesk visit log (GG_Helpdesk) leaks jmolina's password; jmolina-only folder + no network logon → runas is mandatory (T1078.002) | ws01 | ✅ |
| `e10_lateral`        | obj-09: service only jmolina may reconfigure → SYSTEM; disabled services logging on as `svc-inventory` and `adm-dortega` → LSA-secret loot (T1543.003/T1003.004) | ws01 | ✅ |
| `e10_admcred`        | `adm-dortega` gets a password different from the DA's | dc01 | ✅ |
| `e17_targeted_roast` | obj-10: svc-inventory GenericWrite → svc-filesync (no SPN, weak password under a legacy PSO) → targeted Kerberoast; domain lockout policy (T1558.003) | dc01 | ✅ |
| `fs01_admin_loot`    | obj-10: svc-filesync is local admin on FS01; admin-only DirSync folder with lromero's AES-protected credential (T1552.001) | fs01 | ✅ |
| `e18_dirsync_acl`    | obj-11/12: lromero AddSelf → GG_DirSync_Admins (DirSync$ share flag) → the group holds WriteDacl on the domain root → grant DCSync (T1098.007, T1222.001) | dc01 | ✅ |
| `e13_dcsync`         | obj-12: retired account with reversible encryption; its password (the flag) only via DCSync / NTDS.dit (T1003.006) | dc01 | ✅ |
| `e14_persistence`    | obj-13: Tier-0 vault readable only by a ghost group RID → forged PAC (golden/diamond, T1558.001) | dc01 | ✅ |
| `e11_delegacion`     | obj-14 (ampliado): constrained delegation + protocol transition (S4U) | dc01 | ✅ |
| `e11_loot`           | ampliado: disabled deploy-agent service logging on as `svc-deploy` → LSA-secret loot (`_SC_PurpleLabDeployAgent`) | ws02 | ✅ |
| `e08_sebackup`       | obj-15 (ampliado): svc-deploy GenericAll→pserrano (ACL) → Backup Operators → SeBackup → LSA secret (T1222/T1098 + T1003.003) | dc01 | ✅ |
| `e15_adcs_esc1`      | obj-16 (ampliado): ESC1 template enrollable only by `GG_PKI_Enrollment` (adm-dortega) (T1649) | dc02 | ✅ |
| `e16_mssql`          | obj-17 (ampliado): svc-inventory → IMPERSONATE sa → xp_cmdshell | mssql01 | ✅ |

In **lite** the ampliado-only accounts and services (`svc-deploy`, pserrano's
Backup Operators path, the deploy-agent service) are removed by the "retire" play
in `vulns.yml`, so they cannot short-cut the lite chain.

The **web** weaknesses (the three client sites) are built as containers under
[`../../web/`](../../web/), not as Ansible roles; the deploy role `web01_deploy`
brings them up and injects this lab's flags and per-lab secrets.

The pivoting and BloodHound steps plant nothing: they are a consequence of the
topology and of the permissions the other roles create.

The `smbwinrm_*` + `e10_*` roles need `../vars/lateral.yml` (the shared
`adm-dortega` password); the `e11_*` roles need `../vars/delegation.yml` (the
shared `svc-deploy` password). `lab provision` applies them all again on a lab that
is already built; it is safe to repeat.

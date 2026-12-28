# mgmt_hardening

Last step of the deploy (`ansible/deploy/site.yml`, section 5). The Vagrant boxes
ship **world-known logins**: `vagrant/vagrant` everywhere (password SSH on the
bento Linux boxes, WinRM on the Windows ones) and DC01's `Administrator` starts as
`vagrant`. The lab's internal zones route freely on purpose (it is a pivoting
challenge), so from the pivot those logins would hand a player GW01 (and its
`soluciones/flags.txt`), root on WEB01 or the whole domain, skipping the chain.

| Host type | What changes |
| --- | --- |
| Linux (gw01, web01) | `PasswordAuthentication no` (Vagrant and Ansible use per-VM keys) |
| Windows members | local `vagrant` and `Administrator` -> **the member's own** random password (`mgmt-password-<vm>`) |
| DC01 (domain) | `CORP\Administrator` and `CORP\vagrant` -> lab management password (`mgmt-password`) |
| Other DCs | marker only (they share the rotated domain accounts) |

The **lab management password** (domain accounts) is random per lab. The
`Vagrantfile` creates it in `.vagrant/ptl/mgmt-password`, plus one password per
Windows **member** in `.vagrant/ptl/mgmt-password-<vm>` (git-ignored; only GW01, the
controller, mounts the repo). Members never get the domain value: if they did, a SAM
dump on WS01 (SYSTEM there is part of the chain, obj-09) or FS01 (admin there is
obj-10) would be the domain
Administrator's NT hash, a pass-the-hash straight to the DC. Each rotated VM gets a
`.vagrant/ptl/hardened-<vm>` marker, and from then on:

* Ansible (`group_vars/windows.yml` -> `ptl_mgmt_host_password`,
  `domain_admin_password`) logs in with that VM's password;
* Vagrant's own WinRM channel uses it (`node.winrm.password` in the `Vagrantfile`);
* `vagrant destroy` deletes the VM's marker (a rebuilt box is `vagrant/vagrant` again).

The rotation is **scheduled a few seconds out as SYSTEM**, so the WinRM call that
schedules it returns before the password it is using changes; the role then waits
until the host accepts the new password and only then writes the marker.

To log in to a Windows VM by hand (VirtualBox console, RDP from GW01), use
`vagrant` or `Administrator` with that VM's password: `.vagrant/ptl/mgmt-password`
on the DCs (domain accounts), `.vagrant/ptl/mgmt-password-<vm>` on the members.

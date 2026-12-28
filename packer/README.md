# Packer skeleton — prebuilt boxes / OVAs (optional)

**Vagrant + Ansible from the repo is the primary way to ship this lab**
(see *How it is built* in the root README). This Packer skeleton exists only
for the case where a target platform **requires** prebuilt images (OVAs), or where
you want faster `vagrant up`s by publishing pre-provisioned boxes to Vagrant Cloud.

> **Status: skeleton.** `packer validate` passes (confirmed on arm64 macOS with the
> vagrant + ansible plugins), but no full `packer build` has run yet — there is no
> hypervisor/VM to build against. Treat it as a starting point and finish the wiring
> on a real x86-64 host with the provider.

## The idea

Reuse the **same base boxes and the same Ansible** as the Vagrantfile. The Packer
`vagrant` builder boots a base box, runs the relevant Ansible, and outputs a new
**pre-provisioned box** (which you can also repackage to an OVA). `web01.pkr.hcl` is
the worked example (WEB01 is the cleanest standalone VM).

**Prerequisites:** Packer, and **Ansible on your `PATH`** — `ansible-playbook`
specifically. The Ansible provisioner plugin shells out to `ansible-playbook` even
during `packer validate`, so validation fails with `executable file not found` if
only `ansible-galaxy`/`pywinrm` are installed.

```bash
cd packer
packer init .
PACKER_LOG=1 packer build web01.pkr.hcl      # outputs output/web01/package.box
```

## The three trade-offs (why this is NOT the default)

1. **Windows licensing.** The Windows boxes are Microsoft *evaluation* images. With
   Vagrant each user pulls them from Vagrant Cloud themselves; an OVA you hand out
   redistributes Windows. Keep that in mind before exporting DC01/WS01.
2. **Flags are baked.** A prebuilt image freezes ONE flag set. The live `vagrant up`
   regenerates `ctf_flags` per deploy; an image can't. If you must prebuild, decide
   whether a fixed flag set is acceptable (e.g. a per-company build).
3. **AD is multi-VM.** Packer builds each image in isolation. DC01 can be promoted as
   a standalone forest root at build time, but **WS01's domain join needs a running
   DC**, which doesn't exist during WS01's isolated build. So a prebuilt WS01 must
   join the domain **on first boot** (a startup task / a light Ansible pass against
   the running DC), not at image-build time. Plan for this per-VM:

   | VM | Buildable standalone with Packer? | First-boot step still needed |
   |---|---|---|
   | GW01 | yes (router/firewall) | none |
   | WEB01 | yes (containers) | none (the backup job only needs FS01 at run time) |
   | DC01 | yes (promote forest root) | none |
   | WS01 | partially (OS) | **domain join** (needs DC up) |
   | FS01 | partially (OS) | **domain join** (needs DC up) |

## What to finish

- **roles_path / config.** The `ansible` provisioner sets `ANSIBLE_CONFIG` and
  `ANSIBLE_ROLES_PATH` to the repo's, so the roles resolve — confirm the relative
  paths on your layout.
- **The `soluciones/flags.txt` write** in the `flags` role uses `playbook_dir`; under
  Packer that path differs, so either adjust it or ignore the organizer file for
  image builds.
- **OVA export.** The `vagrant` builder emits a `.box`. To get an OVA, add it as a box
  and `vagrant package` / `VBoxManage export` a throwaway VM (virtualbox only).
- **Replicate** `web01.pkr.hcl` for `gw01`/`dc01`/`fs01`, each with its own
  `provision-*.yml` wrapper applying that host's roles.

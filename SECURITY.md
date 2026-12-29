# Security

## The lab is vulnerable on purpose

Tenant 0 is a pentesting lab: the weaknesses in its targets are its content, not
security bugs. A new way to solve an objective, or a shortcut that skips part of the
chain, is welcome as a normal issue (please keep the details in a collapsed block so
it does not spoil the lab for others).

## What does count as a security issue

Anything that makes the lab unsafe for the person who builds it or for the networks
around it. For example:

- a lab VM that can be reached from your real network, or a lab service published on
  an address of your computer other than `127.0.0.1`;
- the wrapper or the build running something on your computer beyond what the
  [guide](docs/getting-started.md#4-what-each-step-does) says it does;
- a download of the build that is not checked and could be replaced;
- the flags or the passwords of a lab ending up in a place that is not git-ignored;
- a lab VM reaching another lab VM in a way the lab's own firewall is meant to stop.

## How to report one

Use GitHub's private reporting if this repository offers it (**Security** tab →
**Report a vulnerability**). If it does not, open an issue that says only that you
have a security report, with no details, and a maintainer will get in touch to take
it in private.

## How the lab is kept apart

- The lab's networks are internal networks of the hypervisor (VirtualBox internal
  networks or VMware LAN segments). No adapter is bridged to your real network.
- Each VM keeps the hypervisor's NAT adapter, which Vagrant uses to manage it and the
  build uses to download packages. On VirtualBox every VM has a private one; on VMware
  the VMs share one NAT network and each guest blocks the others there (`lab verify`
  tests it).
- On VirtualBox the few ports the host needs (the scoreboard, and the ones Vagrant
  manages the VMs through) are forwarded on `127.0.0.1` only, and the remote desktop
  forward that the Windows images bring with them is turned off. A test with real
  Vagrant checks that nothing else is left. On VMware nothing is forwarded.
- Your Kali joins the lab on the edge network, which has no Internet access.
- The repository folder is shared only with GW01, never with a target, and the flags
  and passwords of a lab stay in git-ignored files.
- The management logins the VM images come with are closed at the end of the build.

Never attach a lab VM to a real network, and use what you learn here only on systems
you own or are authorised to test.

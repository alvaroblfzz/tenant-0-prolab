# Contributing to Tenant 0

Thanks for trying the lab. This page says how to report a problem, where each part
of the lab lives and how to check a change before sending it.

## Before anything else: no spoilers, no secrets

- Keep **solutions and flags** out of issue titles, pull request titles and commit
  messages. If a report needs the details of a step, put them inside a collapsed
  block (`<details>`), so nobody reads them by accident.
- Never paste `soluciones/flags.txt` or anything from `.vagrant/ptl/`: they are the
  flags and the passwords of your lab.

## The lab does not build

Most failed builds are explained by the lab itself:

```bash
lab check                      # is this computer ready? (changes nothing)
lab diagnose logs/<the log>    # explains a failed run from its log
lab up                         # run it again: it carries on from where it stopped
```

`lab` is `.\lab.cmd` on Windows and `./lab.sh` on Linux and macOS. The
[troubleshooting table](docs/getting-started.md#9-if-something-fails) covers the
failures seen so far, and [docs/lessons-learned.md](docs/lessons-learned.md) explains
why each of them happens.

If that does not solve it, open an issue with the *build problem* form. It asks for:

- your operating system, your hypervisor and its version, your RAM and free disk;
- the command you ran and what it printed at the end;
- the output of `lab check`;
- the log of the run, from the `logs/` folder (or what `lab diagnose` said about it).

## Something in the lab does not behave as designed

Say which objective it is by its number on the scoreboard, what you expected and what
you got, and how the lab was built (hypervisor, profile, a fresh build or a
re-provisioned one). `lab verify` tells whether the lab itself is healthy: include its
output.

## Changing the lab

Where things live, and the one place to edit each of them:

| What | Where | Notes |
|---|---|---|
| The VMs, their networks and the two profiles | `Vagrantfile` | Comments are in Spanish |
| What the build configures | `ansible/deploy/` (`site.yml` and its roles) | Runs inside GW01 |
| The weaknesses and the flags | `ansible/vulns/`, one role per weakness | [ansible/vulns/README.md](ansible/vulns/README.md) |
| The sites and their containers | `web/` | What a page serves is part of the game: no author notes in it |
| The scoreboard | `scoreboard/` | Its machine list is generated |
| The machine list, the map, the attack path and the banner | `tools/prolab/machines.yml` | Then run `python3 tools/prolab/build.py`; do not edit the drawings by hand |
| The wrapper | `lab.sh` and `lab.ps1` | Keep both in step: every command exists in both |
| Known failures and their fixes | `tools/diagnose.tsv` | Shared by both wrappers |
| The guide | `docs/getting-started.md` and `docs/getting-started.es.md` | Keep the Spanish one in line with the English one |

A fix comes with a test that fails without it. The lab takes hours to build, so the
tests check each layer as close to the real thing as they can without building it.

## Check your change

```bash
python3 tools/validate-deploy.py .         # the deployment's rules (firewall, ports, sites...)
python3 tools/prolab/build.py --check      # machine list, drawings and scoreboard agree
bash tools/tests/test-providers.sh         # the VirtualBox and VMware options
bash tools/tests/test-wrapper-retry.sh     # lab.sh's retry layer
bash tools/tests/test-flags-persist.sh     # the flags stay the same between runs
bash tools/tests/test-guarded-role.sh      # the weakness roles' guard
bash tools/tests/test-linux-box.sh         # which Ubuntu image the lab uses
pwsh tools/tests/test-powershell.ps1       # lab.ps1 and the PowerShell tools
bash tools/tests/test-routes-stay.sh       # WEB01's routes across a restart (needs Docker)
bash tools/tests/test-boxes-first.sh       # every image is fetched before the first VM (needs Vagrant)
bash tools/tests/test-host-ports.sh        # no port of the lab listens beyond 127.0.0.1 (needs Vagrant)
ansible-playbook --syntax-check ansible/deploy/site.yml
```

CI runs the same checks on every pull request ([How it is tested](README.md#how-it-is-tested)).
A change to the build itself should also say whether it was tried on a real lab, on
which hypervisor, and whether `lab verify` was green afterwards.

## Style

- The repository is written in English. The fictional company's Active Directory is in
  Spanish on purpose: it is a Spanish company.
- Line endings are set by `.gitattributes`: LF everywhere, CRLF for `.ps1` and `.cmd`.
- One topic per pull request, with a description of what changed and how it was tested.

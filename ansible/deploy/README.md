# Container deployment (web stack + scoreboard)

`deploy.yml` generates this deployment's flags (once, same set everywhere) and
brings up the containers with them injected:

- **web01_deploy** (WEB01): Docker + `web/` stack (the three client sites, the
  provider's portal and the front proxy); injects the Medisync and Aether flags
  via `.env`, seeds the bank's Grafana dashboard and the cross-tenant export with
  theirs.
- **gw01_scoreboard** (GW01): the scoreboard with this deployment's `flags.json`
  key (kept outside the web root, mounted read-only).

It is one layer of [`site.yml`](site.yml), the playbook that `lab up` and
`lab provision` run from GW01: after the domain exists and before the AD-side
weaknesses.

Domain passwords are random per lab (`.vagrant/ptl/`), so the credentials the sites
leak really authenticate.
The whole picture and the flag matrix: [`docs/integration.md`](../../docs/integration.md).

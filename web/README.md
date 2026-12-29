# WEB01 — the lab's web services (containers)

Everything the player attacks over the web lives here, in containers on WEB01.
**The weaknesses are intentional** and the environment is **isolated** behind GW01.
There is no real data and no real credential.

The lab's **entry** is the clients' public sites, co-hosted on WEB01. The web is only
the door: most of the lab is Active Directory (FS01, WS01, DC01).

Every container carries the `hostname` of its machine in the ProLab (single source:
[`tools/prolab/machines.yml`](../tools/prolab/machines.yml)). The prefix says whose it
is: KC the bank, MS the health insurer, AE the industrial client, PL the provider,
whose internal systems keep its old name, PurpleLab.

| Container (hostname) | Objective(s) | What it is |
|---|---|---|
| `bank-site` (KC-WWW01) + `grafana` (KC-DASH01) | obj-01 | The bank's public site (KronoCapital) and its client-dashboards portal. **The way in.** |
| `medisync` (MS-PORTAL01) + `health-db` (MS-DB01) | obj-02, obj-04 | The health insurer's public site (Medisync), its member portal and its database. **Side objectives.** |
| `aether` (AE-OPS01) | obj-03, obj-05 | The industrial client's public site (AetherIndustrial) and its operations console. The **only foothold**, and the way to root on the shared node. |
| `portal` (PL-WWW01) | — | The provider's public site (Tenant 0) with `robots.txt` and `sitemap.xml`, which hint that every client has its own subdomain without saying which. Static, nothing to exploit. |
| `proxy` (PL-PROXY01) | — | nginx: the public vhosts on `:80`, which is what GW01 forwards from the edge. The bare IP and any unknown name redirect to `tenant0.lab`. |

On the WEB01 **host** (not a container) there is also the tenants' backup job. How
each piece is exploited, with its ATT&CK mapping and its mitigation, is in the
organizer's [`docs/scenarios.md`](../docs/scenarios.md) (**spoilers**).

How a request from the edge gets to a site:

```mermaid
flowchart TB
  G["<b>GW01</b><br/>forwards only :80 and :3000<br/>from the edge"]
  subgraph WEB01["WEB01 · one Docker network, web"]
    direction TB
    P["<b>proxy</b> · PL-PROXY01<br/>nginx: picks the site by its Host header,<br/>any other name redirects to tenant0.lab"]
    GR["<b>grafana</b> · KC-DASH01<br/>published directly"]
    S1["<b>portal</b><br/>PL-WWW01"]
    S2["<b>bank-site</b><br/>KC-WWW01"]
    S3["<b>medisync</b><br/>MS-PORTAL01"]
    S4["<b>aether</b><br/>AE-OPS01"]
    DB[("<b>health-db</b> · MS-DB01<br/>no port published")]
    P --> S1
    P --> S2
    P --> S3
    P --> S4
    S3 --> DB
  end
  G -- ":80" --> P
  G -- ":3000" --> GR
```

## Run it locally (development)

```bash
cd web
docker compose up --build
```

The sites are reached **by name**, as in the lab, through the nginx proxy. Add this to
your `hosts` file (Windows: `C:\Windows\System32\drivers\etc\hosts`, as administrator;
Linux: `/etc/hosts`):

```
127.0.0.1  tenant0.lab bank.tenant0.lab health.tenant0.lab industrial.tenant0.lab
```

The clients' **public** sites (what is attacked from the edge), on port **80**:

- Bank:     http://bank.tenant0.lab  (Grafana at http://bank.tenant0.lab:3000)
- Health:   http://health.tenant0.lab
- Industry: http://industrial.tenant0.lab

The provider's site: http://tenant0.lab (the IP and any other name redirect there).

The player gets the three names by fuzzing the `Host` header: they are in SecLists'
`subdomains-top1million-5000.txt` and in dirb's `big.txt`, which Kali already ships.
Never write them on a page that is seen earlier; `validate-deploy.py` checks it.

Direct access without names (local testing only, published on `127.0.0.1`): provider
`:8086`, bank `:8083`, health `:8084`, industry `:8085`. On WEB01 only Grafana `:3000`
and the proxy `:80` listen on every interface.

## What the player reads

The page source is part of the game. An HTML comment is served to the player, so
notes about a weakness go in PHP comments, in the compose file or in the scenario
sheets, never in the HTML. `validate-deploy.py` reads every page and fails on author
notes, on links and forms that go nowhere and on anchors without a target.

The styles are built with Tailwind and the fonts are self-hosted, so no page asks the
Internet for anything: see [`assets-src/`](assets-src/README.md).

## In the lab

Ansible deploys it (`ansible/deploy/roles/web01_deploy`). The **flags**
(`TENANT0{...}`) and the credentials are injected at deploy time (environment
variables and templates): **they are not in the repository**. GW01 publishes only
WEB01's `:80` (the sites) and `:3000` (the bank's Grafana, direct, with no proxy in
front). Everything else (Medisync's database, FS01, WS01, DC01) is reached only from
the inside, pivoting through the foothold.

> ⚠️ Deliberately vulnerable code, for education. Never deploy it outside an isolated
> lab.

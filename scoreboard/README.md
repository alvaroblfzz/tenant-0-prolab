# Challenge scoreboard (flag portal)

A dedicated portal where the player reviews and **submits** the flags they find
(HTB ProLab style), branded as **Tenant 0**. It lists the **8 machines** by
hostname from the start (11 in the extended profile), with each machine's progress (a machine is *owned* once
all its flags are in), and the **13 objectives** across 7 phases (17 in the extended profile), from the
internet to the domain, each tagged with the machine it lives on.

The machine list, the machine tags and the counters are generated from
[`tools/prolab/machines.yml`](../tools/prolab/machines.yml) by
`python3 tools/prolab/build.py`; edit the roster there, not in `index.html`.

## How it works

- **Static frontend** (Fable design) in [`web/`](web/): `index.html`,
  `styles.css`, `script.js`.
- **Backend**: `web/submit.php`. Receives the flag via POST and replies in JSON
  with whether it is correct and which objective it maps to
  (`{ "ok": true, "objective": "obj-06" }`). The comparison is constant-time
  (`hash_equals`).
- **Progress is stored in the browser** (localStorage): reloading keeps the
  completed objectives marked. The backend is stateless.

## The key is never exposed

The flag list (objective → flag) lives in a file **outside the web root**
(`/var/www/flags.json`, while Apache serves `/var/www/html`). No endpoint returns
it: `submit.php` only compares and replies yes/no + objective.

That is why the scoreboard must run on a host the player **cannot compromise**
(e.g. **GW01**), never on WEB01 (which the player roots).

## Run it locally

```bash
cd scoreboard
docker compose up --build -d
# open http://localhost:8090
```

With the sample key ([`flags.sample.json`](flags.sample.json)), these flags mark
each objective: `TENANT0{dev-bank-grafana}` → #01, `TENANT0{dev-health-idor}` → #02, …
(see the file for the full map, e.g. `TENANT0{dev-fs01_share}` → #06).

## Real deployment (still to be wired with Ansible)

- The `flags` role generates the deployment's **random** flags.
- Those same flags are injected **into the targets** (client containers, WEB01, FS01,
  WS01, DC01…) and
  **into the scoreboard**, producing a `flags.json` (objective → flag) mounted at
  `/var/www/flags.json` (see `docker-compose.yml`). That keeps them in sync.
- `flags.json` (the real one, per deployment) is in `.gitignore`: never committed.
- Reachable from the Kali box (WAN) on a port published by GW01.

## Still to write

The per-objective hint texts and some placeholders are still samples; they will
be written without revealing the solution.

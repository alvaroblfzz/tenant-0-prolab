#!/usr/bin/env python3
"""Static validation for the downloadable CTF's provisioning.

Run from the repo root (CI does: `python3 tools/validate-deploy.py .`):
  * every YAML under ansible/deploy + the base playbooks + vars parses;
  * every deploy Jinja template renders with realistic vars;
  * the rendered nftables ruleset passes `nft -c`;
  * flags.json renders to valid JSON with 13 objectives (17 in ampliado); the
    compose override, the lab-routes unit, the WEB01 backup job and the WS01
    answer file render;
  * the AD-focused line holds: every compose secret has a per-lab value in env.j2,
    no container mounts the Docker socket (root on WEB01 is the tenant backup hook,
    obj-05), the provider tools are gone, the domain roles run on the right hosts
    and in order, the extended routes (svc-deploy) exist only in ampliado, the lab
    management hardening runs last and no domain password is a fixed value in the
    repo (svc-filesync's is a weak dictionary word on purpose, under a lockout).

No VMs/Docker needed. `ansible-playbook --syntax-check` and `packer validate` are
run separately by the workflow. Exit code is non-zero if any check fails.
"""
import sys
import os
import glob
import json
import shutil
import subprocess
import tempfile

import yaml
from jinja2 import Environment, FileSystemLoader, ChainableUndefined

ROOT = sys.argv[1] if len(sys.argv) > 1 else "."
ok = True


def check(label, cond, detail=""):
    global ok
    print(("PASS " if cond else "FAIL ") + label + ((" -- " + detail) if detail and not cond else ""))
    if not cond:
        ok = False


# 1) YAML parse
yaml_files = glob.glob(os.path.join(ROOT, "ansible/deploy/**/*.yml"), recursive=True)
yaml_files += [os.path.join(ROOT, f) for f in [
    "ansible/dominio.yml", "ansible/ad-estructura.yml", "ansible/unir-dominio.yml",
    "ansible/dns-dc.yml", "ansible/dc02.yml", "ansible/inventory.yml",
    "ansible/vars/empresa.yml", "ansible/vars/lateral.yml", "ansible/vars/delegation.yml",
    "ansible/vulns/vulns.yml",
]]
for f in sorted(set(yaml_files)):
    try:
        with open(f) as fh:
            list(yaml.safe_load_all(fh))
        check("yaml " + os.path.relpath(f, ROOT), True)
    except Exception as e:  # noqa: BLE001
        check("yaml " + os.path.relpath(f, ROOT), False, str(e))

# 2) Jinja render of templates
env = Environment(loader=FileSystemLoader(ROOT), undefined=ChainableUndefined)
FLAG_ORDER = [
    "bank_grafana", "health_idor", "aether_cmdi", "xtenant", "web01_root",       # obj-01..05
    "fs01_share", "ws01_foothold", "e09_runas", "ws01_system", "fs01_admin",     # obj-06..10
    "dc01_addself", "e13_dcsync", "e14_persistencia",                            # obj-11..13
]
FLAG_EXT = ["e11_delegacion", "e08_sebackup", "e15_adcs", "e16_mssql"]          # obj-14..17
flags = {k: "TENANT0{%s}" % k for k in FLAG_ORDER + FLAG_EXT}


def render(rel, ctx):
    return env.get_template(rel).render(**ctx)


# nftables + nft -c (sudo when not root, e.g. on CI runners)
try:
    nft_text = render("ansible/deploy/roles/gw01_firewall/templates/nftables.conf.j2", dict(
        edge_subnet="10.50.0.0/24", dmz_subnet="10.10.50.0/24",
        internal_subnets=["10.10.10.0/24", "10.10.20.0/24", "10.10.40.0/24", "10.10.50.0/24"],
        web01_dmz_ip="10.10.50.10", gw01_edge_ip="10.50.0.1", docker_bridge_cidr="172.16.0.0/12",
        gw01_ssh_port=22, gw01_scoreboard_port=8090, web_ports=[80, 3000]))
    check("render nftables.conf.j2", True)
    # The kernel check needs the `nft` binary (Linux). On a host without it
    # (e.g. macOS) we skip it rather than fail: CI runs on Linux and enforces it.
    if shutil.which("nft") is None:
        print("SKIP nft -c nftables.conf -- nft not installed on this host")
    else:
        fd, nftpath = tempfile.mkstemp(suffix=".nft")
        with os.fdopen(fd, "w") as tf:
            tf.write(nft_text)
        cmd = (["sudo"] if hasattr(os, "geteuid") and os.geteuid() != 0 else []) + ["nft", "-c", "-f", nftpath]
        r = subprocess.run(cmd, capture_output=True, text=True)
        check("nft -c nftables.conf", r.returncode == 0, r.stderr.strip())
except Exception as e:  # noqa: BLE001
    check("render nftables.conf.j2", False, str(e))

# env.j2 — every live line KEY=VALUE and every compose password set per lab
import re
try:
    envtext = render("ansible/deploy/roles/web01_deploy/templates/env.j2", dict(
        ctf_flags=flags, web_health_db_root_pass="s3cr3t-root", web_health_db_pass="s3cr3t-health"))
    bad = [ln for ln in envtext.splitlines() if ln.strip() and not ln.strip().startswith("#") and "=" not in ln]
    check("env.j2 lines are KEY=VALUE", not bad, str(bad))
    envkeys = {ln.split("=", 1)[0].strip(): ln.split("=", 1)[1]
               for ln in envtext.splitlines() if ln.strip() and not ln.strip().startswith("#")}
    compose = open(os.path.join(ROOT, "web/docker-compose.yml")).read()
    secret_names = sorted({m for m in re.findall(r"\$\{([A-Z0-9_]+):-", compose)
                           if re.search(r"PASS(WORD)?$", m)})
    missing = [n for n in secret_names if not envkeys.get(n)]
    check("env.j2 sets every compose password (%d)" % len(secret_names), not missing, str(missing))
    check("env.j2 delivers the obj-02/obj-03 flags",
          envkeys.get("FLAG_HEALTH_IDOR") == flags["health_idor"] and envkeys.get("FLAG_AETHER_CMDI") == flags["aether_cmdi"])
except Exception as e:  # noqa: BLE001
    check("render env.j2", False, str(e))

# WEB01 backup job (obj-05) and the WS01 answer file (obj-06) render
try:
    job = render("ansible/vulns/roles/web01_backup_hook/templates/ptl-tenant-backup.sh.j2", dict(
        backup_hooks_dir="/opt/purplelab/web/hosting/hooks", backup_log="/var/log/ptl-tenant-backup.log",
        backup_fs_ip="10.10.10.30", backup_share="HostingBackups"))
    fd, jpath = tempfile.mkstemp(suffix=".sh")
    with os.fdopen(fd, "w") as tf:
        tf.write(job)
    r = subprocess.run(["bash", "-n", jpath], capture_output=True, text=True)
    check("tenant backup job renders and parses (bash -n)", r.returncode == 0 and "pre-backup.sh" in job, r.stderr)
    import xml.dom.minidom
    ua = render("ansible/vulns/roles/fs01_deploy_share/templates/WS01-unattend.xml.j2", dict(
        flag_fs01_share=flags["fs01_share"], domain_netbios="CORP", dortega_user="dortega"))
    xml.dom.minidom.parseString(ua.encode())
    check("WS01 answer file renders to valid XML with the AutoLogon block and the flag",
          "<AutoLogon>" in ua and "__PASSWORD_B64__" in ua and flags["fs01_share"] in ua)
except Exception as e:  # noqa: BLE001
    check("render obj-05/obj-06 templates", False, str(e))

# AD-focused line (static)
try:
    cdoc = yaml.safe_load(open(os.path.join(ROOT, "web/docker-compose.yml")))
    sock = sorted(n for n, svc in cdoc["services"].items()
                  if any("docker.sock" in str(v) for v in (svc.get("volumes") or [])))
    check("no container mounts the Docker socket (root on WEB01 = the backup hook)", not sock, str(sock))
    gone = sorted(set(cdoc["services"]) & {"superset", "opsdb", "mariadb", "glpi", "glpi-db", "helpdesk-bot", "vhost-dev"})
    check("the provider's internal tools are retired", not gone, str(gone))
    hooks = [str(v) for v in (cdoc["services"]["aether"].get("volumes") or [])]
    check("the Aether tenant mounts its host-side backup-hook folder (obj-05)",
          any(v.endswith(":/opt/ptl-hosting/hooks") for v in hooks)
          and os.path.isfile(os.path.join(ROOT, "web/hosting/hooks/aether/pre-backup.sh")), str(hooks))
    fwd = yaml.safe_load(open(os.path.join(ROOT, "ansible/deploy/roles/gw01_firewall/defaults/main.yml")))
    gports = [str(x) for x in (cdoc["services"]["grafana"].get("ports") or [])]
    check("GW01 publishes only the client sites (:80) and the bank's Grafana (:3000)",
          fwd.get("web_ports") == [80, 3000] and any(x.startswith("3000:3000") for x in gports),
          f"web_ports={fwd.get('web_ports')} grafana={gports}")
    wide = sorted(f"{n}:{p}" for n, svc in cdoc["services"].items()
                  for p in (str(x) for x in (svc.get("ports") or []))
                  if not p.startswith("127.0.0.1:"))
    check("WEB01 publishes only :3000 (Grafana) and :80 (proxy) beyond loopback",
          wide == ["grafana:3000:3000", "proxy:80:80"], str(wide))
    proxy = open(os.path.join(ROOT, "web/proxy/default.conf")).read()
    check("the proxy has no internal :8080 listener any more", "listen 8080" not in proxy)

    # The player finds the client sites by fuzzing subdomains of tenant0.lab: robots.txt
    # says they exist, and no page may write a name down except that client's own.
    check("the bare IP and unknown names redirect to http://tenant0.lab",
          re.search(r"listen 80 default_server;\s+server_name _;\s+return 302 http://tenant0\.lab\$request_uri;", proxy))
    sites = dict(re.findall(r"server_name ([a-z0-9.-]+);[^}]*?proxy_pass http://([a-z-]+);", proxy))
    clients = {n: s for n, s in sites.items() if n != "tenant0.lab"}
    check("the proxy serves tenant0.lab and three client subdomains of it",
          sites.get("tenant0.lab") == "portal" and len(clients) == 3
          and all(n.endswith(".tenant0.lab") for n in clients), str(sites))
    check("the proxy reuses its connections to the sites (a big wordlist must not end in 502s)",
          all(re.search(r"upstream " + re.escape(s) + r"\s*{[^}]*keepalive \d+;", proxy) for s in sites.values()))
    leaks = []
    for base in ("web/portal/src", "web/kronocapital/src", "web/kronocapital/grafana", "web/medisync/src",
                 "web/medisync/health-db", "web/aether/src", "scoreboard/web"):
        for path in glob.glob(os.path.join(ROOT, base, "**", "*"), recursive=True):
            if not os.path.isfile(path):
                continue
            text = open(path, encoding="utf-8", errors="ignore").read()
            for name, service in clients.items():
                own = os.path.normpath(os.path.join("web", cdoc["services"][service]["build"], "src"))
                if name in text and base != own:
                    leaks.append(f"{name} in {os.path.relpath(path, ROOT)}")
    check("no page gives a client site's name away before the fuzzing", not leaks, str(leaks))
    check("robots.txt hints that each client has its own subdomain",
          "subdomain of tenant0.lab" in open(os.path.join(ROOT, "web/portal/src/robots.txt")).read())

    # What a site serves is part of the game. An HTML comment reaches the player (a PHP
    # one stays on the server), so author notes in it give the weakness away; a link
    # or a form that goes nowhere makes the site look like a prop.
    notes = re.compile(r"attack|weakness|vulnerab|inject|exploit|unsanit|unescap|idor|\bxss\b|sqli"
                       r"|challenge|\bctf\b|\bflag|obj-\d|foothold|air-gapped|intentional", re.I)
    spoilers, dead, orphans = [], [], []
    pages = (glob.glob(os.path.join(ROOT, "web", "*", "src", "**", "*"), recursive=True)
             + glob.glob(os.path.join(ROOT, "scoreboard", "web", "**", "*"), recursive=True))
    for path in sorted(pages):
        if not path.endswith((".html", ".php")):
            continue
        rel = os.path.relpath(path, ROOT)
        served = re.sub(r"<\?(?:php|=).*?(?:\?>|\Z)", "PHP", open(path, encoding="utf-8").read(), flags=re.S)
        if rel.startswith("web" + os.sep):      # the scoreboard is about flags: only the targets
            spoilers += [f"{rel}: {' '.join(c.split())[:60]}" for c in re.findall(r"<!--(.*?)-->", served, re.S)
                         if notes.search(c)]
        dead += [f"{rel}: {m}" for m in re.findall(r'href="#?"|onsubmit="return false"', served)]
        ids = set(re.findall(r'\bid="([^"]+)"', served))
        orphans += [f"{rel}: #{a}" for a in sorted(set(re.findall(r'href="#([^"]+)"', served)) - ids)]
    check("no served page carries author notes in its HTML comments", not spoilers, str(spoilers))
    check("no link or form on the sites or the scoreboard goes nowhere", not dead, str(dead))
    check("every in-page link on the sites and the scoreboard has its target", not orphans, str(orphans))

    vulns = yaml.safe_load(open(os.path.join(ROOT, "ansible/vulns/vulns.yml")))
    roles_by_hosts = {}
    unguarded = []
    for play in vulns:
        listed = [r if isinstance(r, str) else r.get("role") for r in play.get("roles", [])]
        unguarded.extend(r for r in listed if r not in ("flags", "e15_adcs_esc1", "e16_mssql"))
        # Weakness roles are applied through guarded_role.yml in a loop (a failure is
        # recorded, not fatal): their names live in the `loop` of that include.
        for t in play.get("tasks", []):
            if t.get("ansible.builtin.include_tasks") == "guarded_role.yml":
                listed.extend(t.get("loop", []))
        roles_by_hosts.setdefault(str(play.get("hosts")), []).extend(listed)
    check("every weakness role goes through guarded_role.yml (a failure must not stop the run)",
          not unguarded, str(unguarded))
    check("guarded_role.yml and summary.yml exist",
          all(os.path.isfile(os.path.join(ROOT, "ansible/vulns", f)) for f in ("guarded_role.yml", "summary.yml")))
    site = open(os.path.join(ROOT, "ansible/deploy/site.yml")).read()
    check("site.yml ends with the summary, after the management hardening",
          site.rstrip().endswith("- import_playbook: ../vulns/summary.yml")
          and site.index("mgmt_hardening") < site.index("summary.yml"))
    allroles = [r for rs in roles_by_hosts.values() for r in rs]
    missing_roles = [r for r in allroles if not os.path.isdir(os.path.join(ROOT, "ansible/vulns/roles", r))]
    check("every role in vulns.yml exists", not missing_roles, str(missing_roles))
    check("WEB01 gets the backup-hook weakness", roles_by_hosts.get("web01") == ["web01_backup_hook"],
          str(roles_by_hosts.get("web01")))
    check("FS01 gets the Deploy share and the admin loot",
          roles_by_hosts.get("fs01") == ["fs01_deploy_share", "fs01_admin_loot"], str(roles_by_hosts.get("fs01")))
    dc = roles_by_hosts.get("dc01", [])
    check("DC01 (lite) runs the targeted Kerberoast, the ACL chain, DCSync and persistence",
          all(r in dc for r in ("e17_targeted_roast", "e18_dirsync_acl", "e13_dcsync", "e14_persistence"))
          and not any(r in dc for r in ("e11_delegacion", "e08_sebackup")), str(dc))
    ext = [h for h, rs in roles_by_hosts.items() if "e11_delegacion" in rs]
    check("svc-deploy (S4U / SeBackup) exists only in ampliado",
          len(ext) == 1 and "ws02" in ext[0] and "no_such_host" in ext[0], str(ext))
    ws = roles_by_hosts.get("ws01", [])
    check("WS01: WinRM, then runas, then the weak service",
          ws == ["smbwinrm_access", "e09_runas", "e10_lateral"], str(ws))
    check("svc-deploy's loot is WS02-only (no lite fallback to WS01)",
          not any("e11_loot" in rs and "'ws01'" in h for h, rs in roles_by_hosts.items()))
    roast = yaml.safe_load(open(os.path.join(ROOT, "ansible/vulns/roles/e17_targeted_roast/defaults/main.yml")))
    cands = roast.get("roast_candidates") or []
    check("svc-filesync's password is drawn per lab from dictionary words (>= 50)",
          len(cands) >= 50 and len(set(cands)) == len(cands) and all(c.isalnum() and len(c) >= 8 for c in cands)
          and "roast_seed" in str(roast.get("roast_target_password")), str(len(cands)))
    check("the domain lockout throttles online guessing (<= 5 attempts)",
          0 < int(roast.get("lockout_threshold", 0)) <= 5)

    site = yaml.safe_load(open(os.path.join(ROOT, "ansible/deploy/site.yml")))
    last_plays = [p for p in site if "tasks" in p and any(
        "mgmt_hardening" in json.dumps(t) for t in p["tasks"])]
    check("management hardening (key-only SSH, random admin password) is in site.yml",
          len(last_plays) >= 3, str(len(last_plays)))
    gv = yaml.safe_load(open(os.path.join(ROOT, "ansible/deploy/inventory/group_vars/all.yml")))
    pw = {k: gv[k] for k in ("dsrm_password", "usuarios_password", "admins_password",
                             "servicios_password", "dortega_password", "backup_operator_password",
                             "mssql_sa_password", "ptl_svc_deploy_password", "ptl_adm_dortega_password")}
    pw.update({"usuarios_passwords." + k: v for k, v in (gv.get("usuarios_passwords") or {}).items()})
    pw.update({"servicios_passwords." + k: v for k, v in (gv.get("servicios_passwords") or {}).items()})
    fixed = sorted(k for k, v in pw.items() if "lookup('ansible.builtin.password'" not in str(v))
    check("every domain password is random per lab (no value printed in the repo)", not fixed, str(fixed))
    leaked = {"usuarios_passwords.lromero", "usuarios_passwords.jmolina",
              "servicios_passwords.svc-webbackup", "servicios_passwords.svc-inventory"}
    check("each leaked account has its OWN password (not the shared one)", leaked <= set(pw), str(sorted(leaked - set(pw))))
    lat = yaml.safe_load(open(os.path.join(ROOT, "ansible/vars/lateral.yml")))
    dlg = yaml.safe_load(open(os.path.join(ROOT, "ansible/vars/delegation.yml")))
    check("svc-deploy / adm-dortega take the per-lab value in the Vagrant run",
          "ptl_svc_deploy_password" in str(dlg.get("svc_deploy_password"))
          and "ptl_adm_dortega_password" in str(lat.get("adm_dortega_password")))
    check("Vagrant run re-applies AD passwords on every provision (ptl_force_passwords)",
          gv.get("ptl_force_passwords") is True
          and open(os.path.join(ROOT, "ansible/ad-estructura.yml")).read().count("ptl_force_passwords") == 3)
    vf = open(os.path.join(ROOT, "Vagrantfile")).read()
    check("FS01 is part of the lite profile (10.10.10.30) and joins the domain as a server",
          re.search(r'name: "fs01".*"servers"=>"10\.10\.10\.30"', vf) is not None
          and "%w[fs01 bkp01 mssql01]" in vf
          and os.path.isfile(os.path.join(ROOT, "ansible/deploy/inventory/host_vars/fs01.yml")))
except Exception as e:  # noqa: BLE001
    check("AD-focused line checks", False, str(e))

# flags.json.j2 -> valid JSON. lite/default = obj-01..13; ampliado adds obj-14..17.
try:
    base = json.loads(render("ansible/deploy/roles/gw01_scoreboard/templates/flags.json.j2", dict(ctf_flags=flags)))
    check("flags.json.j2 valid JSON + obj-01..13 in order (lite/default)",
          base == {"obj-%02d" % (i + 1): flags[k] for i, k in enumerate(FLAG_ORDER)}, str(base))
    amp = json.loads(render("ansible/deploy/roles/gw01_scoreboard/templates/flags.json.j2",
                            dict(ctf_flags=flags, profile="ampliado")))
    check("flags.json.j2 adds obj-14..17 in ampliado (S4U, SeBackup, ESC1, MSSQL)",
          amp == dict(base, **{"obj-%02d" % (14 + i): flags[k] for i, k in enumerate(FLAG_EXT)}), str(sorted(amp)))
    ftasks = open(os.path.join(ROOT, "ansible/vulns/roles/flags/tasks/main.yml")).read()
    check("the flags role generates every scenario id", all(("- " + k) in ftasks for k in FLAG_ORDER + FLAG_EXT))
    sample = json.load(open(os.path.join(ROOT, "scoreboard/flags.sample.json")))
    check("scoreboard/flags.sample.json has obj-01..13", sorted(sample) == sorted(base), str(sorted(sample)))
except Exception as e:  # noqa: BLE001
    check("render flags.json.j2", False, str(e))

# The scoreboard container reads the key as www-data through a bind mount, so the
# rendered file must not be root-only (a 0640 root:root key refused every flag).
try:
    tasks = yaml.safe_load(open(os.path.join(ROOT, "ansible/deploy/roles/gw01_scoreboard/tasks/main.yml")))
    key = [t for t in tasks if isinstance(t, dict)
           and (t.get("ansible.builtin.template") or {}).get("src") == "flags.json.j2"]
    mode = int(str(key[0]["ansible.builtin.template"]["mode"]), 8) if key else 0
    check("scoreboard key (flags.json) is readable by the container user", bool(key) and mode & 0o004 != 0, f"mode={oct(mode)}")
except Exception as e:  # noqa: BLE001
    check("scoreboard key task parses", False, str(e))

# Ansible and its collections come from one pinned release on PyPI and nothing from
# Ansible Galaxy: when Galaxy went offline for days no lab could be built, and a
# floating "newest version" is a different lab every month.
try:
    pins = [line.strip() for line in open(os.path.join(ROOT, "ansible/requirements.txt"))
            if line.strip() and not line.lstrip().startswith("#")]
    check("ansible/requirements.txt pins one exact release of the ansible package",
          sum(bool(re.fullmatch(r"ansible==\d+(\.\d+)+", p)) for p in pins) == 1, str(pins))
    setup = open(os.path.join(ROOT, "tools/controller-setup.sh")).read()
    code = "\n".join(line for line in setup.splitlines() if not line.lstrip().startswith("#"))
    check("the controller installs that release and downloads nothing from Ansible Galaxy",
          "ansible/requirements.txt" in code and "ansible-galaxy" not in code)
except Exception as e:  # noqa: BLE001
    check("the controller's Ansible is pinned", False, str(e))

# Two things that stopped the first live build on VMware. Vagrant's VMware utility has no
# address for a VM whose name has just changed, so the Vagrantfile loads the lab's own
# lookup; and `vagrant up` skips a VM whose first configuration failed, so the wrappers
# force the configuration until it has finished once.
try:
    vf = open(os.path.join(ROOT, "Vagrantfile")).read()
    check("on VMware the Vagrantfile loads the lookup of a renamed VM's address",
          os.path.isfile(os.path.join(ROOT, "tools/ptl-vmware-lease.rb"))
          and bool(re.search(r'if VMWARE\n\s+require_relative "tools/ptl-vmware-lease"\n\s+PtlVmwareLease\.install!', vf)))
    check("... and still keeps VMware Tools out of it (it may report the lab address)",
          "v.enable_vmrun_ip_lookup = false" in vf)
    for wrapper in ("lab.sh", "lab.ps1"):
        text = open(os.path.join(ROOT, wrapper), newline="").read()
        check(f"{wrapper}: up repeats the configuration until it has finished once",
              "vagrant up --provision" in text and ".vagrant" in text and "configured" in text
              and not re.search(r"""(run_retry up vagrant up;|Invoke-WithWatchdog 'up' 'vagrant up'\))""", text))
    check("destroying a VM clears the mark of a finished configuration",
          bool(re.search(r"trigger\.after :destroy.*?PTL_CONFIGURED", vf, re.S)))
except Exception as e:  # noqa: BLE001
    check("VMware address lookup and resumable up", False, str(e))

# A VM breaks when its disk gives no answer for half a minute, and that is what downloading
# and unpacking a 10 GB image does to a slow disk. So the images of all the VMs are fetched
# before the first one is created (tools/tests/test-boxes-first.sh proves the order with
# real Vagrant), and a VM that drops its SSH session is tried again and explained.
try:
    vf = open(os.path.join(ROOT, "Vagrantfile")).read()
    check("the first VM fetches the images of all of them before it is created",
          bool(re.search(r"if boxes_first && m\.equal\?\(machines\.first\)\n\s+node\.trigger\.before :up do", vf))
          and "Vagrant::Action::Builtin::HandleBox" in vf)
    check("... but only when the whole lab is brought up, not a VM asked for by name",
          "boxes_first = (ARGV & names).empty? &&" in vf)
    check("... and if that step itself breaks, the lab is built as before (a failed download still stops it)",
          bool(re.search(r"rescue Vagrant::Errors::VagrantError\n\s+raise\b.*\nrescue StandardError => e\n", vf)))
    check("VirtualBox: the remote desktop forward the Windows images bring is turned off (it would listen on every address)",
          bool(re.search(r'node\.vm\.provider "virtualbox" do \|vb, override\|.*?override\.vm\.network "forwarded_port", guest: 3389, '
                         r'host: 53389, id: "tcp53389", disabled: true if windows\.\(m\)\n\s+end\n', vf, re.S)))
    check("... and every port the lab forwards itself is on 127.0.0.1",
          all('host_ip: "127.0.0.1"' in l or "disabled: true" in l for l in vf.splitlines() if '"forwarded_port"' in l and not l.lstrip().startswith("#")))
    for wrapper in ("lab.sh", "lab.ps1"):
        text = open(os.path.join(ROOT, wrapper), newline="").read()
        check(f"{wrapper}: a VM that dropped its SSH session gets another try",
              "Connection (reset|aborted|refused)|SSH connection was reset|" in text)
        check(f"{wrapper}: VMware not answering Vagrant about its networks gets another try",
              "|available VMware adapters in use'" in text)
    rows = [l.split("\t") for l in open(os.path.join(ROOT, "tools/diagnose.tsv")).read().splitlines() if l and not l.startswith("#")]
    check("... and diagnose explains it", any(r[0] == "SSH connection was reset" and len(r) == 3 for r in rows))
    check("... and diagnose explains that one too, by the second line of the message (Vagrant wraps them)",
          all(len(r) == 3 for r in rows) and any(r[0] == "available VMware adapters in use on this system" for r in rows))
except Exception as e:  # noqa: BLE001
    check("images first and SSH resets", False, str(e))

# compose override + lab-routes unit
try:
    d = yaml.safe_load(render("ansible/deploy/roles/gw01_scoreboard/templates/compose.override.yml.j2", dict(scoreboard_port=8090)))
    check("compose.override.yml.j2 valid YAML + port", d["services"]["scoreboard"]["ports"] == ["8090:80"], str(d))
except Exception as e:  # noqa: BLE001
    check("render compose.override.yml.j2", False, str(e))

# WEB01's routes through GW01: three layers (role lab_routing). The whole of it runs on a
# real systemd in tools/tests/test-routes-stay.sh; here, what each file must say.
try:
    ctx = dict(lab_routes=["10.10.10.0/24", "10.10.20.0/24"], lab_gateway="10.10.50.1")
    tpl = "ansible/deploy/roles/lab_routing/templates/"
    conf = render(tpl + "90-ptl-lab-routes.conf.j2", ctx)
    check("lab routes: systemd-networkd adds each of them with the lab NIC's address",
          conf.count("[Route]") == 2 and conf.count("Gateway=10.10.50.1") == 2
          and "Destination=10.10.10.0/24" in conf and "Destination=10.10.20.0/24" in conf, conf)
    sh = render(tpl + "ptl-lab-routes.sh.j2", ctx)
    check("ptl-lab-routes.sh.j2 renders routes", sh.count("/usr/sbin/ip route replace") == 2)
    check("... and adds only the ones that are missing", sh.count("route show exact") == 2)
    unit = lambda text: [l.strip() for l in text.splitlines() if l.strip() and not l.lstrip().startswith("#")]
    svc = unit(render(tpl + "ptl-lab-routes.service.j2", ctx))
    check("ptl-lab-routes.service.j2 runs the script", "ExecStart=/usr/local/sbin/ptl-lab-routes.sh" in svc)
    # A oneshot that stays "active" after its script ends is never started again: the timer
    # ran it once after boot and the routes it had to put back stayed lost.
    check("... and does not stay active, so the timer can start it again",
          "Type=oneshot" in svc and not any(l.startswith("RemainAfterExit") for l in svc), str(svc))
    tmr = unit(render(tpl + "ptl-lab-routes.timer.j2", ctx))
    check("ptl-lab-routes.timer.j2 runs it every minute, from boot",
          {"OnBootSec=1min", "OnUnitActiveSec=1min", "Unit=ptl-lab-routes.service"} <= set(tmr), str(tmr))
    tasks = yaml.safe_load(open(os.path.join(ROOT, "ansible/deploy/roles/lab_routing/tasks/main.yml")))
    names = [t["name"] for t in tasks]
    check("... and the role ends by checking that every route is there",
          names[-1] == "Every lab route is in place" and "failed_when" in tasks[-1], str(names))
    v = open(os.path.join(ROOT, "tools/verify-lab.sh"), encoding="utf-8").read()
    check("lab verify asks WEB01 for its routes through GW01",
          "WEB01 routes the lab networks through GW01" in v and "route show exact" in v)
except Exception as e:  # noqa: BLE001
    check("lab routes (role lab_routing)", False, str(e))

print("\n==> " + ("ALL STATIC CHECKS PASSED" if ok else "SOME CHECKS FAILED"))
sys.exit(0 if ok else 1)

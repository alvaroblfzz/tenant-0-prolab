#!/usr/bin/env python3
"""Build the ProLab views of the lab from tools/prolab/machines.yml.

Writes:
  docs/img/network-map.svg      every machine, by network (README and PDF)
  docs/img/attack-path.svg      the phases of the scoreboard and the machines each one
                                is played on (README); nothing the scoreboard hides
  docs/img/banner.svg           the README header
  scoreboard/web/index.html     the "Machines" list, the machine tag on each
                                objective and the machines counter
  README.md                     the machines table

and checks that the roster matches the lab: every scoreboard objective lives on
exactly one machine, and every web container has the hostname the roster gives it.

  python3 tools/prolab/build.py          # regenerate
  python3 tools/prolab/build.py --check  # fail if anything is out of date (CI)
"""
import html
import re
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[2]
ROSTER = ROOT / "tools/prolab/machines.yml"
COMPOSE = ROOT / "web/docker-compose.yml"
SCOREBOARD = ROOT / "scoreboard/web/index.html"
README = ROOT / "README.md"
MAP = ROOT / "docs/img/network-map.svg"
PATH = ROOT / "docs/img/attack-path.svg"
BANNER = ROOT / "docs/img/banner.svg"

esc = html.escape


def load():
    data = yaml.safe_load(ROSTER.read_text())
    for m in data["machines"] + data["others"]:
        m.setdefault("profile", "lite")
        m.setdefault("objectives", [])
        m.setdefault("scope", "in")
        m["host"] = m["hostname"].lower()
        m["id"] = "m-" + m["host"]
    return data


# --- checks ---------------------------------------------------------------------

def check(data, page):
    errors = []
    tiles = re.findall(r'<li class="objetivo" id="(obj-\d+)"', page)
    owner = {}
    for m in data["machines"]:
        for o in m["objectives"]:
            if o in owner:
                errors.append(f"{o} is on both {owner[o]} and {m['hostname']}")
            owner[o] = m["hostname"]
    lite = [m for m in data["machines"] if m["profile"] == "lite"]
    for t in tiles:
        if t not in owner:
            errors.append(f"scoreboard objective {t} is on no machine")
        elif all(t not in m["objectives"] for m in lite):
            errors.append(f"scoreboard objective {t} is on an extended-only machine")
    for o, h in owner.items():
        m = next(x for x in data["machines"] if x["hostname"] == h)
        if m["profile"] == "lite" and o not in tiles:
            errors.append(f"{o} ({h}) has no tile on the scoreboard")

    services = yaml.safe_load(COMPOSE.read_text())["services"]
    rostered = {}
    for m in data["machines"] + data["others"]:
        if m.get("service"):
            rostered[m["service"]] = m
    for name, svc in services.items():
        if name not in rostered:
            errors.append(f"compose service {name} is missing from the roster")
        elif svc.get("hostname") != rostered[name]["host"]:
            errors.append(f"compose service {name}: hostname {svc.get('hostname')!r}, roster says {rostered[name]['host']!r}")
    for name in rostered:
        if name not in services:
            errors.append(f"roster service {name} is not in web/docker-compose.yml")
    return errors


# --- network map (SVG) ------------------------------------------------------------

C = {
    "bg": "#101119", "panel": "#171925", "panel2": "#1d2030", "line": "#3a3e55",
    "text": "#ecebf5", "muted": "#9aa0b8", "dim": "#6b7088", "accent": "#a98bf0",
    "flag": "#6d41ba", "linux": "#f5b94a", "windows": "#4ea1ff",
    "edge": "#ff7a6b", "dmz": "#f5b94a", "hosting": "#3fd2c0", "servers": "#4ea1ff",
    "users": "#5fd68f", "storage": "#94a0b8", "ad": "#4ea1ff",
}
SANS = "Inter, 'Segoe UI', Helvetica, Arial, sans-serif"
MONO = "'JetBrains Mono', Consolas, 'DejaVu Sans Mono', monospace"
NODE_W, NODE_H = 196, 54


def t(x, y, s, size=12, color=None, weight=400, family=SANS, anchor="start", spacing=0):
    ls = f' letter-spacing="{spacing}"' if spacing else ""
    return (f'<text x="{x}" y="{y}" font-family="{family}" font-size="{size}" '
            f'font-weight="{weight}" fill="{color or C["text"]}" text-anchor="{anchor}"{ls}>{esc(s)}</text>')


def os_icon(x, y, os):
    if os == "windows":
        c = C["windows"]
        return "".join(f'<rect x="{x + dx}" y="{y + dy}" width="6.5" height="6.5" rx="1" fill="{c}"/>'
                       for dx in (0, 7.5) for dy in (0, 7.5))
    c = C["linux"]
    return (f'<rect x="{x}" y="{y}" width="14" height="14" rx="3" fill="none" stroke="{c}" stroke-width="1.4"/>'
            f'<path d="M{x + 3} {y + 4.5}l2.6 2.5-2.6 2.5M{x + 7.5} {y + 10}h3.5" fill="none" stroke="{c}" '
            f'stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"/>')


def logo(x, y, size):
    """The Tenant 0 mark: a slashed zero in a rounded square."""
    k = size / 36
    return (f'<rect x="{x}" y="{y}" width="{size}" height="{size}" rx="{9 * k:.1f}" fill="#1d1733" '
            f'stroke="{C["accent"]}" stroke-width="{1.5 * k:.2f}"/>'
            f'<ellipse cx="{x + 18 * k:.1f}" cy="{y + 18 * k:.1f}" rx="{6.5 * k:.1f}" ry="{9.3 * k:.1f}" fill="none" '
            f'stroke="#fff" stroke-width="{2.9 * k:.2f}"/>'
            f'<path d="M{x + 12.8 * k:.1f} {y + 25.9 * k:.1f}L{x + 23.2 * k:.1f} {y + 10.1 * k:.1f}" '
            f'stroke="{C["accent"]}" stroke-width="{2.6 * k:.2f}" stroke-linecap="round"/>')


def flag_badge(x, y, n):
    w = 36 if n < 10 else 42
    return (f'<rect x="{x - w}" y="{y}" width="{w}" height="18" rx="9" fill="{C["flag"]}"/>'
            f'<path d="M{x - w + 9} {y + 13.5}v-9.5h6.5l-1.6 2.4 1.6 2.4h-6.5" fill="#fff" stroke="#fff" '
            f'stroke-width="1" stroke-linejoin="round"/>'
            + t(x - 10, y + 13, str(n), 11, "#fff", 700, MONO, "end"))


def node(m, x, y, w=NODE_W, h=NODE_H, stacked=False):
    """One machine. stacked=True puts the IP and the role on separate lines (narrow nodes)."""
    target = bool(m["objectives"])
    extended = m["profile"] == "ampliado"
    out_of_scope = m["scope"] == "out"
    border = C["accent"] if target else C["line"]
    dash = ' stroke-dasharray="5 4"' if extended else ""
    fill = C["panel2"] if target else C["panel"]
    name_color = C["text"] if target else C["muted"]
    s = [f'<g><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="8" fill="{fill}" stroke="{border}" '
         f'stroke-width="{1.6 if target else 1}"{dash}/>',
         os_icon(x + 12, y + 12, m["os"]),
         t(x + 34, y + 24, m["hostname"], 13.5, name_color, 700, MONO)]
    sub_color = C["muted"] if target else C["dim"]
    limit = int((w - 24) / 6.1)
    # Player-facing map: machine IPs are intentionally omitted (they are discovered
    # by scanning/pivoting, not handed out). Only the given edge entry stays, in the
    # header and scope boxes.
    if stacked:
        s.append(t(x + 12, y + 52, m["role"], 11, sub_color))
        if len(m["role"]) > limit:
            raise SystemExit(f"{m['hostname']}: role {m['role']!r} is too long for the map ({limit} chars)")
    else:
        sub = "out of scope" if out_of_scope else m["role"]
        if len(sub) > limit:
            raise SystemExit(f"{m['hostname']}: {sub!r} is too long for the map ({limit} chars)")
        s.append(t(x + 12, y + 43, sub, 11, sub_color))
    if target:
        s.append(flag_badge(x + w - 8, y - 9, len(m["objectives"])))
    s.append("</g>")
    return "".join(s)


def box(x, y, w, h, label, color, sub="", dashed=False, fill=None):
    dash = ' stroke-dasharray="7 5"' if dashed else ""
    s = [f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="12" fill="{fill or C["panel"]}" '
         f'fill-opacity="{0.55 if fill is None else 1}" stroke="{color}" stroke-opacity="0.75" stroke-width="1.4"{dash}/>',
         f'<rect x="{x + 14}" y="{y - 11}" width="{len(label) * 7.6 + 22}" height="22" rx="11" fill="{C["bg"]}" '
         f'stroke="{color}" stroke-width="1.2"/>',
         t(x + 25, y + 4, label, 11.5, color, 700, SANS, spacing=1)]
    if sub:
        s.append(t(x + w - 16, y + 22, sub, 11, C["dim"], 400, MONO, "end"))
    return "".join(s)


def link(points, color=None, label=None, lx=None, ly=None, anchor="middle"):
    d = "M" + " L".join(f"{x} {y}" for x, y in points)
    s = f'<path d="{d}" fill="none" stroke="{color or C["line"]}" stroke-width="2" stroke-linejoin="round"/>'
    if label:
        s += t(lx, ly, label, 10.5, C["muted"], 400, MONO, anchor)
    return s


def network_map(data):
    by = {m["hostname"]: m for m in data["machines"] + data["others"]}
    nets = {n["id"]: n for n in data["networks"]}
    lab = data["lab"]
    lite = [m for m in data["machines"] if m["profile"] == "lite"]
    flags = sum(len(m["objectives"]) for m in lite)
    flags_ext = sum(len(m["objectives"]) for m in data["machines"])
    W, H = 1320, 1064
    s = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" '
         f'role="img" aria-labelledby="map-title map-desc">',
         f'<title id="map-title">{esc(lab["name"])}: network map</title>',
         f'<desc id="map-desc">Every machine of the lab by network: {len(lite)} machines and {flags} flags '
         f'in the lite profile, {len(data["machines"])} machines and {flags_ext} flags in the extended one.</desc>',
         f'<rect width="{W}" height="{H}" fill="{C["bg"]}"/>']

    # Header
    s.append(logo(30, 28, 46))
    s.append(t(90, 52, lab["name"].upper(), 30, C["text"], 800, SANS, spacing=3))
    s.append(t(90, 78, f'ProLab network map · {lab["tagline"]}', 13, C["muted"]))
    lite_nets = [n for n in data["networks"] if n.get("profile", "lite") == "lite"]
    stats = [(str(len(lite)), "machines"), (str(flags), "flags"), (str(len(lite_nets)), "networks"), ("1", "AD domain")]
    x = W - 30
    for value, label in reversed(stats):
        w = 26 + len(value) * 11 + len(label) * 7.2
        x -= w
        s.append(f'<rect x="{x}" y="34" width="{w}" height="34" rx="17" fill="{C["panel2"]}" stroke="{C["line"]}"/>')
        s.append(t(x + 14, 57, value, 16, C["accent"], 800, SANS))
        s.append(t(x + 20 + len(value) * 11, 56, label, 12, C["muted"]))
        x -= 10

    # Row 1: EDGE, GW01, scope
    e = nets["edge"]
    s.append(box(30, 120, 330, 132, e["name"], C["edge"]))
    kali = {"hostname": "KALI", "os": "linux", "role": "the player's attack box", "ip": "10.50.0.100",
            "objectives": [], "profile": "lite", "scope": "in"}
    s.append(node(kali, 50, 158, 290, NODE_H))
    s.append(t(50, 236, "Reaches only GW01: :80 :3000 :8090", 10.5, C["dim"], 400, MONO))

    gw = by["GW01"]
    s.append(f'<rect x="505" y="128" width="270" height="104" rx="10" fill="{C["panel2"]}" stroke="{C["muted"]}" stroke-width="1.4"/>')
    s.append(os_icon(519, 142, "linux"))
    s.append(t(541, 154, "GW01", 15, C["text"], 800, MONO))
    s.append(t(519, 178, "gateway · nftables firewall", 11.5, C["muted"]))
    s.append(t(519, 196, "10.50.0.1 — the one IP you are given", 11, C["dim"], 400, MONO))
    s.append(t(519, 216, "scoreboard :8090 · out of scope", 11, C["dim"], 400, MONO))
    s.append(link([(360, 180), (505, 180)], C["edge"]))
    s.append(t(432, 170, "DNAT :80 :3000", 10.5, C["muted"], 400, MONO, "middle"))
    s.append(t(432, 198, "→ WEB01", 10.5, C["muted"], 400, MONO, "middle"))

    s.append(box(930, 120, 360, 132, "SCOPE", C["accent"]))
    s.append(t(950, 162, "Start: one IP on the edge, 10.50.0.1", 11.5, C["muted"]))
    s.append(t(950, 186, "In scope: every machine with a flag", 11.5, C["muted"]))
    s.append(t(950, 210, "Out of scope: GW01 and the scoreboard", 11.5, C["muted"]))
    s.append(t(950, 234, "Goal: own them all, up to the domain", 11.5, C["muted"]))

    # Trunk from GW01 to the domain segments (runs right of the DMZ)
    s.append(link([(700, 232), (700, 280), (1302, 280), (1302, 796)], C["line"]))
    s.append(link([(640, 232), (640, 306)], C["dmz"]))

    # Row 2: DMZ with WEB01 and the hosting network
    d = nets["dmz"]
    s.append(box(30, 306, 1210, 424, d["name"], C["dmz"]))
    s.append(node(by["WEB01"], 50, 342, 330, NODE_H))
    s.append(t(400, 364, "The shared-hosting node: every tenant site runs as a container on its", 11.5, C["muted"]))
    s.append(t(400, 383, "Docker network (below); the node's backup job runs the tenants' hooks as root.", 11.5, C["muted"]))
    h = nets["hosting"]
    s.append(box(50, 424, 1170, 292, h["name"], C["hosting"],
                 sub="Docker bridge 'web' on WEB01 · tenants reach each other"))
    groups = [
        ("KronoCapital · bank", ["KC-WWW01", "KC-DASH01"], 66, 1),
        ("Medisync · health", ["MS-PORTAL01", "MS-DB01"], 300, 1),
        ("AetherIndustrial · OT", ["AE-OPS01"], 534, 1),
        ("Tenant 0 · provider (public site)", ["PL-WWW01", "PL-PROXY01"], 768, 1),
    ]
    for title, hosts, gx, cols in groups:
        gw_ = NODE_W * cols + 16 * (cols - 1) + 24
        s.append(f'<rect x="{gx}" y="466" width="{gw_}" height="236" rx="10" fill="{C["bg"]}" '
                 f'fill-opacity="0.55" stroke="{C["line"]}" stroke-dasharray="2 4"/>')
        s.append(t(gx + 12, 488, title, 11.5, C["hosting"], 700, SANS))
        for i, hn in enumerate(hosts):
            col, row = (i % cols, i // cols) if cols > 1 else (0, i)
            s.append(node(by[hn], gx + 12 + col * (NODE_W + 16), 504 + row * 62))

    # Row 3: the Active Directory segments
    s.append(f'<rect x="30" y="774" width="1280" height="222" rx="14" fill="none" stroke="{C["ad"]}" '
             f'stroke-opacity="0.45" stroke-dasharray="3 5" stroke-width="1.4"/>')
    s.append(t(48, 984, f'ACTIVE DIRECTORY · {lab["domain"]}', 11.5, C["ad"], 700, SANS, spacing=1.5))
    sv, us, st = nets["servers"], nets["users"], nets["storage"]
    w3, h3, step = 150, 70, 162
    sx, ux, tx = 46, 46 + 16 + 4 * step + 16, 46 + 16 + 4 * step + 16 + 16 + 2 * step + 4 + 16
    s.append(link([(1302, 796), (sx + 330, 796), (sx + 330, 818)], C["line"]))
    s.append(link([(ux + 170, 796), (ux + 170, 818)], C["line"]))
    s.append(link([(tx + 104, 796), (tx + 104, 818)], C["line"]))
    s.append(box(sx, 818, 16 + 4 * step, 140, sv["name"], C["servers"]))
    for i, hn in enumerate(["DC01", "FS01", "DC02", "MSSQL01"]):
        s.append(node(by[hn], sx + 16 + i * step, 864, w3, h3, stacked=True))
    s.append(box(ux, 818, 16 + 2 * step + 4, 140, us["name"], C["users"]))
    for i, hn in enumerate(["WS01", "WS02"]):
        s.append(node(by[hn], ux + 16 + i * step, 864, w3, h3, stacked=True))
    s.append(box(tx, 818, 208, 140, st["name"], C["storage"], dashed=True))
    s.append(node(by["BKP01"], tx + 29, 864, w3, h3, stacked=True))

    # Legend
    ly = 1034
    lx = 30
    s.append(flag_badge(lx + 36, ly - 13, 2))
    s.append(t(lx + 46, ly, "flags on the machine: own it by capturing them all", 11.5, C["muted"]))
    lx += 400
    s.append(f'<rect x="{lx}" y="{ly - 12}" width="30" height="16" rx="4" fill="none" stroke="{C["accent"]}" stroke-dasharray="5 4"/>')
    s.append(t(lx + 40, ly, "extended profile only (PROFILE=extended)", 11.5, C["muted"]))
    lx += 330
    s.append(f'<rect x="{lx}" y="{ly - 12}" width="30" height="16" rx="4" fill="{C["panel"]}" stroke="{C["line"]}"/>')
    s.append(t(lx + 40, ly, "no flag", 11.5, C["muted"]))
    lx += 120
    s.append(os_icon(lx, ly - 12, "linux"))
    s.append(t(lx + 22, ly, "Linux", 11.5, C["muted"]))
    lx += 80
    s.append(os_icon(lx, ly - 12, "windows"))
    s.append(t(lx + 22, ly, "Windows", 11.5, C["muted"]))
    s.append("</svg>")
    return "\n".join(s) + "\n"


# --- attack path (SVG) --------------------------------------------------------------

def phases(data, page):
    """The scoreboard's phases in order, with the machines each one is played on.

    Everything here is already on the scoreboard a player sees from the start (phase
    names, which objective belongs to which phase and machine), so the drawing gives
    nothing away."""
    owner = {o: m for m in data["machines"] for o in m["objectives"]}
    out = []
    for m in re.finditer(r'<section class="fase".*?<span class="fase__orden">Phase (\d+)</span>\s*([^<]+)</h3>'
                         r'(.*?)</section>', page, re.S):
        objectives = re.findall(r'<li class="objetivo" id="(obj-\d+)"', m.group(3))
        hosts = []
        for o in objectives:
            if owner[o] not in hosts:
                hosts.append(owner[o])
        out.append({"n": int(m.group(1)), "name": html.unescape(m.group(2).strip()),
                    "objectives": objectives, "machines": hosts})
    if not out:
        raise SystemExit("the scoreboard page has no phases to draw")
    return out


def arrow(x1, y1, x2, y2, color=None):
    """A straight connector with an arrowhead at (x2, y2); horizontal or vertical."""
    c = color or C["muted"]
    if y1 == y2:
        d = 1 if x2 > x1 else -1
        head = f"M{x2 - 7 * d} {y2 - 4.5}L{x2} {y2}L{x2 - 7 * d} {y2 + 4.5}"
    else:
        d = 1 if y2 > y1 else -1
        head = f"M{x2 - 4.5} {y2 - 7 * d}L{x2} {y2}L{x2 + 4.5} {y2 - 7 * d}"
    return (f'<path d="M{x1} {y1}L{x2} {y2}" fill="none" stroke="{c}" stroke-width="2" stroke-linecap="round"/>'
            f'<path d="{head}" fill="none" stroke="{c}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>')


def chips(x_right, y, stats, size=1.0):
    """Stat pills, right-aligned at x_right (the map's header style)."""
    s, x = [], x_right
    for value, label in reversed(stats):
        w = (26 + len(value) * 11 + len(label) * 7.2) * size
        x -= w
        s.append(f'<rect x="{x:.1f}" y="{y}" width="{w:.1f}" height="{34 * size:.1f}" rx="{17 * size:.1f}" '
                 f'fill="{C["panel2"]}" stroke="{C["line"]}"/>')
        s.append(t(round(x + 14 * size, 1), round(y + 23 * size, 1), value, round(16 * size, 1), C["accent"], 800, SANS))
        s.append(t(round(x + (20 + len(value) * 11) * size, 1), round(y + 22 * size, 1), label,
                   round(12 * size, 1), C["muted"]))
        x -= 10 * size
    return "".join(s)


def phase_card(ph, x, y, w, h):
    s = [f'<g><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="10" fill="{C["panel2"]}" stroke="{C["accent"]}" '
         f'stroke-width="1.6"/>',
         t(x + 14, y + 24, f'PHASE {ph["n"]}', 10.5, C["accent"], 700, SANS, spacing=1.5),
         t(x + 14, y + 46, ph["name"], 15, C["text"], 700, SANS)]
    if len(ph["name"]) * 8.4 > w - 28:
        raise SystemExit(f'phase {ph["n"]}: {ph["name"]!r} is too long for its card')
    for i, m in enumerate(ph["machines"]):
        my = y + 62 + i * 21
        s.append(os_icon(x + 14, my, m["os"]))
        s.append(t(x + 36, my + 11.5, m["hostname"], 12, C["muted"], 400, MONO))
    s.append(flag_badge(x + w - 8, y - 9, len(ph["objectives"])))
    s.append("</g>")
    return "".join(s)


def attack_path(data, page):
    lab = data["lab"]
    ph = phases(data, page)
    lite = [m for m in data["machines"] if m["profile"] == "lite"]
    extra = [m for m in data["machines"] if m["profile"] != "lite"]
    flags = sum(len(p["objectives"]) for p in ph)
    # The web part is played on the hosting node and its containers, the rest in the domain.
    web = [p for p in ph if all(m["network"] in ("hosting", "dmz") for m in p["machines"])]
    ad = [p for p in ph if p not in web]
    if not web or not ad or ph != web + ad:
        raise SystemExit("attack path: expected the web phases first and the domain phases after them")
    def card_h(group):      # room for the tallest list of machines in the lane
        return 58 + 21 * max(len(p["machines"]) for p in group) + 12

    pad, gap = 16, 34
    lx, W = 30, 1040
    lw = W - 2 * lx
    y1, ch1 = 112, max(card_h(web), 110)
    h1 = 38 + ch1 + pad
    y2, ch2 = y1 + h1 + 80, card_h(ad)
    h2 = 38 + ch2 + pad
    H = y2 + h2 + 70
    s = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" '
         f'role="img" aria-labelledby="path-title path-desc">',
         f'<title id="path-title">{esc(lab["name"])}: attack path</title>',
         f'<desc id="path-desc">{len(ph)} phases and {flags} flags in one line: '
         + "; ".join(f'phase {p["n"]}, {p["name"]}, on {", ".join(m["hostname"] for m in p["machines"])}' for p in ph)
         + '.</desc>',
         f'<rect width="{W}" height="{H}" rx="16" fill="{C["bg"]}"/>']

    # Header
    s.append(logo(30, 26, 42))
    s.append(t(86, 48, "ATTACK PATH", 24, C["text"], 800, SANS, spacing=2.5))
    s.append(t(86, 71, "One line, no shortcuts: every phase hands over what the next one needs.", 13, C["muted"]))
    s.append(chips(W - 30, 30, [(str(len(ph)), "phases"), (str(len(lite)), "machines"), (str(flags), "flags")]))

    # Lane 1: the web entry
    s.append(box(lx, y1, lw, h1, "WEB · SHARED HOSTING", C["hosting"], sub="eJPT-style web entry"))
    cy, ch = y1 + 38, ch1
    start_w = 236
    cw = (lw - 2 * pad - start_w - gap * len(web)) / len(web)
    x = lx + pad
    s.append(f'<g><rect x="{x}" y="{cy}" width="{start_w}" height="{ch}" rx="10" fill="{C["panel"]}" '
             f'stroke="{C["edge"]}" stroke-width="1.4"/>')
    s.append(t(x + 14, cy + 24, "START", 10.5, C["edge"], 700, SANS, spacing=1.5))
    s.append(t(x + 14, cy + 46, "Your Kali, on the edge", 15, C["text"], 700, SANS))
    s.append(t(x + 14, cy + 71, lab["entry"].split(" ")[0], 12, C["muted"], 400, MONO))
    s.append(t(x + 14, cy + 92, "one IP, no host list, no credentials", 11.5, C["dim"]))
    s.append("</g>")
    x += start_w
    mid = cy + ch / 2
    for p in web:
        s.append(arrow(x + 6, mid, x + gap - 6, mid))
        x += gap
        s.append(phase_card(p, round(x, 1), cy, round(cw, 1), ch))
        x += cw

    # The crossing into the domain
    px = lx + pad + 84
    s.append(arrow(px, y1 + h1 + 10, px, y2 - 20, C["accent"]))
    s.append(t(px + 18, y1 + h1 + 32, "pivot through the hosting node", 12.5, C["text"], 700, SANS))
    s.append(t(px + 18, y1 + h1 + 50, "with a single domain credential", 12, C["muted"]))

    # Lane 2: the domain
    s.append(box(lx, y2, lw, h2, f'ACTIVE DIRECTORY · {lab["domain"]}', C["ad"],
                 sub="CRTP / CRTO-style tradecraft"))
    cy, ch = y2 + 38, ch2
    cw = (lw - 2 * pad - gap * (len(ad) - 1)) / len(ad)
    x = lx + pad
    mid = cy + ch / 2
    for i, p in enumerate(ad):
        if i:
            s.append(arrow(x + 6, mid, x + gap - 6, mid))
            x += gap
        s.append(phase_card(p, round(x, 1), cy, round(cw, 1), ch))
        x += cw

    # Footer: legend and the extended profile
    fy = y2 + h2 + 42
    s.append(flag_badge(lx + 36, fy - 13, 2))
    s.append(t(lx + 46, fy, "flags in the phase", 11.5, C["muted"]))
    s.append(os_icon(lx + 176, fy - 12, "linux"))
    s.append(t(lx + 198, fy, "Linux", 11.5, C["muted"]))
    s.append(os_icon(lx + 250, fy - 12, "windows"))
    s.append(t(lx + 272, fy, "Windows", 11.5, C["muted"]))
    if extra:
        more = sum(len(m["objectives"]) for m in extra)
        note = (f'Extended profile: {more} more flags on {", ".join(m["hostname"] for m in extra)}, '
                f'as bonus routes into the domain')
        s.append(t(W - 30, fy, note, 11.5, C["dim"], 400, SANS, "end"))
    s.append("</svg>")
    return "\n".join(s) + "\n"


# --- README banner (SVG) ------------------------------------------------------------

def banner(data):
    lab = data["lab"]
    lite = [m for m in data["machines"] if m["profile"] == "lite"]
    flags = sum(len(m["objectives"]) for m in lite)
    lite_nets = [n for n in data["networks"] if n.get("profile", "lite") == "lite"]
    W, H = 1280, 360
    s = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" '
         f'role="img" aria-labelledby="banner-title banner-desc">',
         f'<title id="banner-title">{esc(lab["name"])}</title>',
         f'<desc id="banner-desc">{esc(lab["name"])}: a web and Active Directory pentesting ProLab. '
         f'{len(lite)} machines, {flags} flags, {len(lite_nets)} networks, one Active Directory domain.</desc>',
         '<defs>'
         f'<linearGradient id="bn-bg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{C["bg"]}"/>'
         '<stop offset="1" stop-color="#1b1535"/></linearGradient>'
         '<radialGradient id="bn-glow" cx="0.82" cy="0.4" r="0.55"><stop offset="0" stop-color="#6d41ba" '
         'stop-opacity="0.38"/><stop offset="1" stop-color="#6d41ba" stop-opacity="0"/></radialGradient>'
         '</defs>',
         f'<rect width="{W}" height="{H}" rx="20" fill="url(#bn-bg)"/>',
         f'<rect width="{W}" height="{H}" rx="20" fill="url(#bn-glow)"/>']

    # The path of the lab, as a quiet drawing on the right: edge, hosting node, domain.
    hops = [("KALI", "linux", C["edge"]), ("WEB01", "linux", C["hosting"]), ("FS01", "windows", C["ad"]),
            ("WS01", "windows", C["ad"]), ("DC01", "windows", C["accent"])]
    by = {m["hostname"]: m for m in data["machines"]}
    for name, _, _ in hops[1:]:
        if name not in by:
            raise SystemExit(f"banner: {name} is not in the roster")
    pts = [(812, 258), (906, 196), (1006, 240), (1104, 150), (1196, 96)]
    d = "M" + " L".join(f"{x} {y}" for x, y in pts)
    s.append(f'<path d="{d}" fill="none" stroke="{C["accent"]}" stroke-opacity="0.55" stroke-width="2" '
             f'stroke-dasharray="2 7" stroke-linecap="round"/>')
    for (x, y), (name, os_, color) in zip(pts, hops):
        last = name == hops[-1][0]
        r = 25 if last else 20
        s.append(f'<circle cx="{x}" cy="{y}" r="{r}" fill="#161827" stroke="{color}" stroke-width="{2.2 if last else 1.6}"/>')
        s.append(os_icon(x - 7, y - 7, os_))
        s.append(t(x, y + r + 18, name, 12, C["text"] if last else C["muted"], 700 if last else 400, MONO, "middle"))
    s.append(flag_badge(pts[-1][0] + 44, pts[-1][1] - 40, flags))

    # Name and pitch
    s.append(logo(64, 62, 84))
    s.append(t(176, 122, lab["name"].upper(), 64, C["text"], 800, SANS, spacing=7))
    s.append(t(66, 196, "A web and Active Directory pentesting ProLab", 27, C["text"], 600, SANS))
    s.append(t(66, 230, "you build on your own PC with one command.", 27, C["text"], 600, SANS))
    s.append(t(66, 266, lab["tagline"], 16, C["muted"]))
    stats = [(str(len(lite)), "machines"), (str(flags), "flags"), (str(len(lite_nets)), "networks"), ("1", "AD domain")]
    x = 64
    for value, label in stats:
        w = 26 + len(value) * 11 + len(label) * 7.2
        s.append(f'<rect x="{x}" y="292" width="{w:.1f}" height="34" rx="17" fill="{C["panel2"]}" stroke="{C["line"]}"/>')
        s.append(t(x + 14, 315, value, 16, C["accent"], 800, SANS))
        s.append(t(x + 20 + len(value) * 11, 314, label, 12, C["muted"]))
        x += w + 10
    s.append("</svg>")
    return "\n".join(s) + "\n"


# --- scoreboard -------------------------------------------------------------------

NET_LABEL = {"hosting": "Hosting", "dmz": "DMZ", "servers": "Servers", "users": "Users"}


def scoreboard(data, page):
    lite = [m for m in data["machines"] if m["profile"] == "lite"]
    owner = {o: m for m in lite for o in m["objectives"]}
    nets = {m["network"] for m in lite}
    items = []
    for m in lite:
        n = len(m["objectives"])
        icon = "#ico-windows" if m["os"] == "windows" else "#ico-linux"
        os_name = "Windows" if m["os"] == "windows" else "Linux"
        items.append(f'''          <li class="maquina" id="{m["id"]}" data-estado="pendiente" data-objetivos="{" ".join(m["objectives"])}">
            <svg class="maquina__so" aria-hidden="true" focusable="false"><use href="{icon}"/></svg>
            <div class="maquina__cuerpo">
              <h3 class="maquina__nombre">{esc(m["hostname"])}</h3>
              <p class="maquina__meta">{os_name} · {NET_LABEL[m["network"]]}</p>
            </div>
            <p class="maquina__flags"><span class="maquina__hechas">0</span>/{n}<span class="oculto-visual"> flags</span></p>
            <p class="estado">
              <svg class="estado__icono" aria-hidden="true" focusable="false"><use href="#ico-pendiente"/></svg>
              <span class="estado__texto">Pending</span>
            </p>
          </li>''')
    section = f'''<!-- prolab:machines:start (generated by tools/prolab/build.py; edit tools/prolab/machines.yml) -->
    <section class="maquinas" aria-labelledby="maquinas-titulo">
      <div class="objetivos__cabecera">
        <h2 class="objetivos__titulo" id="maquinas-titulo">Machines</h2>
        <p class="objetivos__resumen">{len(lite)} machines across {len(nets)} networks. A machine is owned when all its flags are in.</p>
      </div>
      <ol class="maquinas__lista">
{chr(10).join(items)}
      </ol>
    </section>
    <!-- prolab:machines:end -->'''
    page = re.sub(r"<!-- prolab:machines:start.*?<!-- prolab:machines:end -->", lambda _: section, page, flags=re.S)

    # Machine tag on each objective tile (after the phase tag).
    page = re.sub(r'\n\s*<li class="etiqueta etiqueta--maquina">[^<]*</li>', "", page)

    def tag(match):
        oid = match.group(1)
        m = owner.get(oid)
        if not m:
            return match.group(0)
        return match.group(0) + f'\n                <li class="etiqueta etiqueta--maquina">{esc(m["hostname"])}</li>'

    page = re.sub(r'<li class="objetivo" id="(obj-\d+)".*?<ul class="etiquetas">\n\s*<li class="etiqueta">[^<]*</li>',
                  tag, page, flags=re.S)
    page = re.sub(r'(<span id="maquinas-num">0</span> / )\d+', rf"\g<1>{len(lite)}", page)
    return page


# --- README -----------------------------------------------------------------------

def readme(data, text):
    rows = ["| Hostname | OS | Network | Role | Stack | Flags |", "|---|---|---|---|---|---|"]
    for m in data["machines"]:
        os_name = "Windows" if m["os"] == "windows" else "Linux"
        net = next(n for n in data["networks"] if n["id"] == m["network"])
        flags = str(len(m["objectives"]))
        host = f'`{m["hostname"]}`' + (" *(extended)*" if m["profile"] == "ampliado" else "")
        rows.append(f"| {host} | {os_name} | {net['name']} | {m['role']} | {m['detail']} | {flags} |")
    table = ("<!-- prolab:machines-table:start (generated by tools/prolab/build.py) -->\n"
             + "\n".join(rows) + "\n<!-- prolab:machines-table:end -->")
    return re.sub(r"<!-- prolab:machines-table:start.*?<!-- prolab:machines-table:end -->",
                  lambda _: table, text, flags=re.S)


def main():
    check_only = "--check" in sys.argv
    data = load()
    page = SCOREBOARD.read_text()
    errors = check(data, page)
    if errors:
        print("ROSTER ERRORS:\n  " + "\n  ".join(errors))
        return 1
    outputs = {
        MAP: network_map(data),
        PATH: attack_path(data, page),
        BANNER: banner(data),
        SCOREBOARD: scoreboard(data, page),
        README: readme(data, README.read_text()),
    }
    stale = []
    for path, content in outputs.items():
        current = path.read_text() if path.exists() else None
        if current != content:
            stale.append(path.relative_to(ROOT))
            if not check_only:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(content)
    if check_only and stale:
        print("Out of date (run python3 tools/prolab/build.py):", ", ".join(map(str, stale)))
        return 1
    lite = [m for m in data["machines"] if m["profile"] == "lite"]
    print(f"PROLAB OK: {len(lite)} machines / {sum(len(m['objectives']) for m in lite)} flags (lite), "
          f"{len(data['machines'])} / {sum(len(m['objectives']) for m in data['machines'])} (extended)"
          + (f"; wrote {', '.join(map(str, stale))}" if stale and not check_only else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main())

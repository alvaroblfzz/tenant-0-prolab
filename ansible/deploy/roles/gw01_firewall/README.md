# gw01_firewall

Turns GW01 into the lab router/firewall with **nftables**, and publishes the
challenge to the player.

## What it does

- Enables IPv4 forwarding (persistent).
- Installs nftables and deploys `/etc/nftables.conf` (validated with `nft -c`
  before it is written).
- Rules match by **subnet/IP, not interface name**, so VirtualBox/VMware NIC
  renaming (`eth1` vs `enp0s8`) does not break them.

## Policy

| From | To | Allowed? | Why |
|------|----|----------|-----|
| EDGE (Kali) | WEB01 :80, :3000 | yes (via DNAT) | the way in: the client sites (:80) and the bank's Grafana (:3000). GW01 :443 answers with a TCP reset: the lab is HTTP-only |
| EDGE (Kali) | anything else | no | every other port and host stays unreachable until the player pivots through WEB01 |
| INTERNAL | INTERNAL | yes | the lab is about pivoting/lateral movement |
| DMZ (WEB01) | EDGE | yes | the web foothold can throw a reverse shell |
| SERVERS/USERS/STORAGE | EDGE | no | internal victims can't call home: past WEB01 the player tunnels through the foothold |
| any | GW01 :22/:8090 | yes | Vagrant SSH + scoreboard |

NAT: DNAT `GW_EDGE:80,3000 -> WEB01` (`web_ports`), and masquerade for anything headed to the
edge (so the player's Kali, which has no route into the lab, can reply to GW01).

## Routing dependency (handled by provisioning)

The internal hosts keep their Vagrant management NIC as the default route, so the
lab subnets must be routed via GW01 explicitly. The challenge provisioning
(`ansible/deploy/roles/lab_routing`) adds, on every lab host, routes to the other
lab subnets (and, for WEB01, to the edge) via GW01's address on that host's
segment. Without those routes the pivot and the reverse shell can't come back.

## Variables

See `defaults/main.yml` (edge IP, WEB01 IP, web ports, zone subnets, scoreboard
port). Defaults match the lite Vagrant topology.

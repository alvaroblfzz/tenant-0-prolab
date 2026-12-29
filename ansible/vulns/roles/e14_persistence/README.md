# E14 — Persistence after domain compromise (capstone)

Final objective (`obj-13`). The capstone: once the player holds krbtgt's keys
(**E13 DCSync**, obj-12), they forge Kerberos tickets to keep domain-wide access,
with either of two forging techniques.

## The vault (what this role plants)

`C:\PurpleLab\Vault` on DC01, shared as the hidden share `\\dc01\Vault$`. Its
NTFS ACL grants read **only** to `<domain SID>-31337`, a group RID that no longer
exists in Active Directory (the share description says so). No account can be a
member of a group that does not exist, so the clean way in is to **forge the
authorization data**: a ticket whose PAC lists RID 31337 among its groups.

- **Golden ticket:** `ticketer.py -aesKey <krbtgt AES256> -domain-sid <SID> -domain
  corp.purplelab.internal -user-id 500 -groups 513,512,31337 Administrator`, then
  `smbclient.py -k -no-pass -dc-ip <DC01> dc01.corp.purplelab.internal` → `use Vault$`.
  Through a SOCKS tunnel the `-dc-ip` is needed: proxychains' `proxy_dns` otherwise
  answers the KDC lookup by realm name with a made-up address.
  (mimikatz `kerberos::golden ... /groups:513,512,31337`, Rubeus `golden /groups:`.)
- **Diamond ticket:** Rubeus `diamond /groups:513,512,31337 ...` with krbtgt's
  AES key: a real TGT whose PAC is rewritten and re-signed.

A DC administrator could also take ownership of the folder and rewrite its ACL,
but that is a loud privileged change, not the technique this objective teaches.

## The two techniques (offer BOTH, on purpose)

**Golden ticket (noisy).** Forged entirely offline from krbtgt's key. Use the
**AES256** key: a Windows Server 2025 KDC no longer issues RC4 TGTs, so an RC4 one
(`-nthash`) stands out at best and may be refused. The KDC never issued the ticket,
so it shows up as a service-ticket request (**4769**) with **no preceding AS
request (4768)** for that logon, usually with an unusually long lifetime.

**Diamond ticket (stealthy).** Request a **real** TGT from the DC (a legitimate
**4768** appears), decrypt it with krbtgt's **AES** key, modify the PAC (here: add
RID 31337), then re-encrypt and re-sign it. Because it is built on a genuine TGT,
it blends in — almost no anomalous signal.

## Why both

Both open the vault. Offering golden *and* diamond lets the player practise the
two forging methods and weigh their OPSEC trade-off: the offline forgery is
quicker, the modified real TGT is much harder to tell apart from normal traffic.

## ATT&CK
T1558.001 (Golden Ticket); T1558 (Steal or Forge Kerberos Tickets — diamond
variant). Upstream enabler: T1003.006 (DCSync, E13).

## Mitigation
Rotate the krbtgt password **twice** (invalidates forged tickets); enforce AES;
restrict and monitor who can DCSync; alert on replication from non-DC accounts;
keep ticket lifetimes short.

## Testing
Runs against DC01 as part of `vulns.yml`. Idempotent: every run unlocks the vault
(the folder and file are owned by BUILTIN\Administrators), rewrites this
deployment's flag and locks it again. The role ends by reading the ACLs of the
folder and of the file back, and fails the deployment unless they hold exactly the
retired RID plus SYSTEM.

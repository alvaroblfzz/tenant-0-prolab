#!/bin/sh
set -e
# Seed the RCE foothold flag OUTSIDE the docroot (read via the command injection in
# the diagnostics console). In the lab Ansible injects the real random flag; the
# default is for local testing only.
# (Not "${FLAG_CMDI:-TENANT0{...}}": the first "}" would close the expansion and
# append a stray "}" to the real flag.)
flag="${FLAG_CMDI:-}"
[ -n "$flag" ] || flag='TENANT0{dev-ot-foothold-rce}'
printf '%s\n' "$flag" > /var/www/foothold.flag
chmod 644 /var/www/foothold.flag

# Shared-hosting isolation failure (cross-tenant, obj-04): PurpleLab's deploy
# automation drops the SAME tenant provisioning manifest on EVERY managed tenant
# container, listing each tenant's database endpoint and credentials. From the
# command-injection foothold here (obj-03), a shell reads this file and reaches a
# CO-HOSTED tenant's DB over WEB01's shared `web` network (the health tenant's
# credential below unlocks the cross-tenant dump of Medisync's health-db). Written
# OUTSIDE the docroot (not web-browsable); found by post-foothold enumeration.
mkdir -p /opt/ptl-hosting
cat > /opt/ptl-hosting/tenants.conf <<EOF
# PurpleLab Managed Hosting -- tenant provisioning manifest
# Written by deploy-tenant.sh on every managed tenant. Operations use only.
# Shared MariaDB on WEB01's hosting network; one schema per tenant.
[provider]
platform = PurpleLab Managed Hosting
deploy_tool = deploy-tenant.sh
network = web01-hosting

[tenant:kronocapital]
service = grafana
db_host = -
note = client dashboards only (Grafana); no tenant database

[tenant:medisync]
service = medisync
db_host = health-db
db_name = health
db_user = health
db_pass = ${HEALTH_DB_PASS:-healthpass}

[tenant:aether]
service = aether
db_host = -
note = operations portal; no tenant database

[backup]
# tenant-backup runs on the node: tenant pre-backup hooks first, then the
# archive goes to the corporate file server (HostingBackups share).
hooks_dir = /opt/ptl-hosting/hooks
schedule = every 2 minutes (maintenance mode)
EOF
chmod 644 /opt/ptl-hosting/tenants.conf

exec "$@"

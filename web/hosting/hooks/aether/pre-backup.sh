#!/bin/bash
# AetherIndustrial - pre-backup hook
#
# Tenant 0 Managed Hosting runs this hook on the hosting node right before it
# snapshots the tenant (see README.txt). Use it to flush or quiesce your app.
# The operations console is stateless, so there is nothing to do.
echo "aether: nothing to quiesce (stateless console)"

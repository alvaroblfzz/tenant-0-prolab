Tenant 0 Managed Hosting - tenant backup hooks
==============================================

Every managed tenant gets this folder. The hosting node's backup job
(tenant-backup, every few minutes while the platform is in maintenance mode)
runs each tenant's pre-backup.sh on the node, then archives the tenants and
ships the archive to the corporate file server (HostingBackups share).

You may edit pre-backup.sh to flush caches or dump your database before the
snapshot. Its output is written to last-run.log in this folder.

Questions: hosting-ops@purplelab.internal

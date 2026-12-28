# AetherIndustrial — an industrial-automation client co-hosted by PurpleLab (MSP
# narrative). Its own vhost + SCADA-style design. This is the LAST step of the
# linear entry chain: the operator login is a GATE (the credential arrives from the
# bank's Grafana panel, obj-01) and the device-diagnostics tool is OS-command-
# injectable (-> shell as www-data = obj-03, the SINGLE foothold for the whole
# challenge). From here the shared `web` network reaches the co-hosted tenants and
# the provider's internal systems (shared-hosting pivot).
FROM php:8.2-apache

# iputils-ping so the legitimate connectivity check works; the weakness is that the
# host argument is passed to the shell unsanitised (see src/consola.php). The MySQL
# client lets the post-foothold shell dump a co-hosted tenant's database over the
# shared `web` network (cross-tenant, obj-04), using the credential leaked in the
# provider manifest the entrypoint drops.
RUN apt-get update \
 && apt-get install -y --no-install-recommends iputils-ping ca-certificates curl default-mysql-client \
 && rm -rf /var/lib/apt/lists/*

COPY src/ /var/www/html/
COPY docker-entrypoint.sh /usr/local/bin/ptl-entrypoint.sh
RUN chmod +x /usr/local/bin/ptl-entrypoint.sh

# RCE foothold flag seeded OUTSIDE the docroot (read via the command injection).
ENTRYPOINT ["/usr/local/bin/ptl-entrypoint.sh"]
CMD ["apache2-foreground"]

EXPOSE 80

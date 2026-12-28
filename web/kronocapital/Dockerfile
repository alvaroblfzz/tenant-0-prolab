# KronoCapital — a bank client co-hosted by PurpleLab (MSP narrative).
# This container serves ONLY the bank's PUBLIC marketing site (static HTML +
# vendored CSS/fonts). It is NOT the attack surface: the "Client login" link on
# the site points to the bank's "client dashboards" portal, which is a separate
# Grafana container (bank.tenant0.lab:3000) running an INTENTIONALLY VULNERABLE
# version (CVE-2021-43798) — see docker-compose.yml and grafana/grafana.ini.
#
# No PHP app, no database, no Docker socket here: the landing page is plain static
# content with nothing to exploit. The entry chain begins at the Grafana portal.
FROM php:8.2-apache

# Static site only. index.html is self-contained and references /assets/app.css
# (prebuilt Tailwind) + self-hosted fonts, so nothing is fetched from the internet
# (the challenge network is air-gapped).
COPY src/ /var/www/html/

EXPOSE 80

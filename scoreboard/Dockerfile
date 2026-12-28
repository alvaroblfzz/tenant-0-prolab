FROM php:8.2-apache

# The scoreboard is static HTML/CSS/JS + a single PHP endpoint (submit.php).
# It needs no extensions and no database.
COPY web/ /var/www/html/

# The KEY (flag list) lives OUTSIDE the web root (/var/www), so it is never
# served over HTTP. In the real deployment, Ansible generates that deployment's
# flags.json and mounts it here (see docker-compose.yml). The sample copy lets
# you test the portal locally.
COPY flags.sample.json /var/www/flags.json
ENV FLAGS_FILE=/var/www/flags.json

EXPOSE 80

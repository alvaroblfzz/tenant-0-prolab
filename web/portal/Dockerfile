FROM php:8.2-apache

# Tenant 0's public marketing site (the landing every player sees first) plus its
# robots.txt / sitemap.xml. robots.txt hints that the client sites are subdomains of
# this one, without naming them. Static content: the provider's internal staff tools
# were retired, nothing here is exploitable.
COPY src/ /var/www/html/

EXPOSE 80

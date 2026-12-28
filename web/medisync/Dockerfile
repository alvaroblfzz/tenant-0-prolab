# Medisync Salud — a health-insurer client co-hosted by PurpleLab (MSP narrative).
# Its own vhost + design. INTENTIONALLY VULNERABLE member portal: IDOR on the
# medical-report view and stored XSS in the "message your doctor" thread. Shares
# WEB01's `web` network with the other services (shared-hosting pivot).
FROM php:8.2-apache

RUN docker-php-ext-install mysqli

COPY src/ /var/www/html/

EXPOSE 80

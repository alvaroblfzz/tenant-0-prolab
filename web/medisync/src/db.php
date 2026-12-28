<?php
// Medisync member-portal DB connection (health-db). Separate tenant from the
// PurpleLab portal DB: Medisync is a different client co-hosted on the same infra.
$DB_HOST = getenv('DB_HOST') ?: 'health-db';
$DB_NAME = getenv('DB_NAME') ?: 'health';
$DB_USER = getenv('DB_USER') ?: 'health';
$DB_PASS = getenv('DB_PASS') ?: 'healthpass';

$mysqli = @new mysqli($DB_HOST, $DB_USER, $DB_PASS, $DB_NAME);
if ($mysqli->connect_errno) {
    http_response_code(500);
    exit('Service temporarily unavailable.');
}
$mysqli->set_charset('utf8mb4');

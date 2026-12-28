<?php
/*
 * Tenant 0 challenge scoreboard — flag validation.
 *
 * The flag list (the KEY) lives in a file OUTSIDE the web root
 * (default /var/www/flags.json) and is NEVER served or exposed: this endpoint
 * only compares the submitted flag and replies whether it is correct and which
 * objective it maps to. Nothing else.
 *
 * Flags file format (objective -> flag):
 *   { "obj-01": "TENANT0{...}", "obj-02": "TENANT0{...}", ... }
 */

header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');

function responder($datos, $codigo = 200) {
    http_response_code($codigo);
    echo json_encode($datos);
    exit;
}

// Only POST submissions are accepted.
if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
    responder(['ok' => false, 'error' => 'method'], 405);
}

// Load the key from outside the docroot.
$flagsFile = getenv('FLAGS_FILE') ?: '/var/www/flags.json';
$mapa = null;
if (is_readable($flagsFile)) {
    $mapa = json_decode((string) file_get_contents($flagsFile), true);
}
if (!is_array($mapa) || !$mapa) {
    responder(['ok' => false, 'error' => 'config'], 500);
}

// Accepts a JSON body {"flag":"..."} and also a classic form submission.
$flag = '';
$cuerpo = file_get_contents('php://input');
$json = json_decode((string) $cuerpo, true);
if (is_array($json) && isset($json['flag'])) {
    $flag = $json['flag'];
} elseif (isset($_POST['flag'])) {
    $flag = $_POST['flag'];
}
$flag = trim((string) $flag);

if ($flag === '') {
    responder(['ok' => false, 'error' => 'empty']);
}

// Constant-time comparison against each valid flag.
foreach ($mapa as $objetivo => $valor) {
    if (is_string($valor) && hash_equals($valor, $flag)) {
        responder(['ok' => true, 'objective' => $objetivo]);
    }
}

responder(['ok' => false]);

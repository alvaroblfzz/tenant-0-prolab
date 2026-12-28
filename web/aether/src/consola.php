<?php
session_start();
if (empty($_SESSION['op'])) { header('Location: /login.php'); exit; }

$host    = '10.10.20.14';
$out     = null;
$blocked = false;
if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($_POST['host'])) {
    $host = $_POST['host'];
    // === INTENTIONAL WEAKNESS (OS command injection, weak blocklist) =========
    // The host is concatenated straight into a shell command. A developer added a
    // naive "sanitizer" that rejects the obvious command separators ';' and '&',
    // but it is INSUFFICIENT: a pipe, a command substitution $(...) / backticks,
    // or a newline still inject. The player must BYPASS the ';' filter, e.g.
    //     10.10.20.14 | cat /var/www/foothold.flag
    //     10.10.20.14 $(cat /var/www/foothold.flag)
    //     10.10.20.14 `cat /var/www/foothold.flag`
    // Still runs as the web user (www-data) = foothold on this container.
    if (preg_match('/[;&]/', $host)) {
        $blocked = true;                 // filter tripped: no command is run
    } else {
        $out = shell_exec("ping -c 2 -W 1 " . $host . " 2>&1");
    }
    // =========================================================================
}

// Classify the result for a PRODUCT-style display: a normal successful ping shows
// a tidy "reachable" status (no shell/terminal on screen), so it does not look
// like a command runner. Anything else — an unreachable host, an error, or an
// injected command's stdout — falls through to the neutral "response" pane, which
// is where the weakness quietly surfaces when probed.
$reachable = $out !== null
    && preg_match('/\d+\s*(?:bytes|packets).*?(?:from|received)/is', (string)$out)
    && stripos((string)$out, '100% packet loss') === false
    && !preg_match('/unreachable|unknown host|not found|No route|cannot/i', (string)$out);

$devices = [
    ['PLC-01','Line A press','ONLINE','emerald'],
    ['HMI-02','Control room','ONLINE','emerald'],
    ['PUMP-03','Coolant station','DEGRADED','amber'],
    ['VALVE-07','Feed line','OFFLINE','rose'],
    ['SENS-22','Temp array','ONLINE','emerald'],
];
$dot = ['emerald'=>'text-emerald-400','amber'=>'text-amber-400','rose'=>'text-rose-500'];

$PAGE_TITLE = 'Operations console';
require __DIR__ . '/inc/head.php';
?>
  <div class="mb-6">
    <p class="font-mono text-xs uppercase tracking-[0.2em] text-safety-400">// Operations console</p>
    <h1 class="mt-2 font-display text-3xl font-bold text-white">Device operations</h1>
  </div>

  <div class="rounded-lg border border-safety-500/40 bg-safety-500/10 px-5 py-4 mb-8 font-mono text-sm text-steel-200">
    <span class="font-semibold text-safety-400">Operator session established.</span>
    Signed in as <code class="text-safety-300"><?= htmlspecialchars($_SESSION['op'] ?? 'operator') ?></code> · operations console
  </div>

  <div class="grid lg:grid-cols-[1fr_1fr] gap-6">
    <!-- Device status -->
    <div class="rounded-lg border border-steel-800 bg-steel-900/60 overflow-hidden">
      <div class="flex items-center justify-between px-4 h-10 border-b border-steel-800 bg-black/40">
        <span class="font-mono text-xs text-steel-300">DEVICE STATUS</span>
        <span class="font-mono text-[11px] text-steel-500">node: web01 · scada-gw</span>
      </div>
      <table class="w-full font-mono text-xs">
        <tbody class="divide-y divide-steel-800">
          <?php foreach ($devices as $d): ?>
          <tr><td class="px-4 py-3 text-steel-400"><?= $d[0] ?></td><td class="py-3 text-steel-200"><?= $d[1] ?></td><td class="py-3 text-right pr-4"><span class="<?= $dot[$d[3]] ?>">● <?= $d[2] ?></span></td></tr>
          <?php endforeach; ?>
        </tbody>
      </table>
    </div>

    <!-- Device reachability -->
    <div class="rounded-lg border border-steel-800 bg-steel-950 p-6">
      <h2 class="font-display text-lg font-bold text-white">Device reachability</h2>
      <p class="mt-1 text-sm text-steel-400">Check whether a field device is responding on the network.</p>
      <form method="post" action="/consola.php" class="mt-5 flex flex-wrap gap-2 font-mono">
        <input name="host" value="<?= htmlspecialchars($host) ?>" class="flex-1 min-w-0 rounded border border-steel-700 bg-black/40 px-3.5 py-2.5 text-sm text-steel-100 focus:outline-none focus:ring-2 focus:ring-safety-500 focus:border-safety-500" placeholder="device host / IP" />
        <button type="submit" class="rounded bg-safety-500 px-4 py-2.5 text-sm font-semibold text-steel-950 hover:bg-safety-400">Check device</button>
      </form>
      <div class="mt-4 rounded border border-steel-800 bg-black/40 p-4 min-h-[6.5rem]">
        <?php if ($blocked): ?>
          <div class="flex items-center gap-2"><span class="h-2 w-2 rounded-full bg-rose-500"></span><span class="font-mono text-xs text-rose-300">Invalid device address.</span></div>
          <p class="mt-2 font-mono text-[11px] text-steel-500">Enter a valid device host name or IP.</p>
        <?php elseif ($out === null): ?>
          <p class="font-mono text-xs text-steel-500">Enter a device address and run a reachability check.</p>
        <?php elseif ($reachable): ?>
          <div class="flex items-center gap-2"><span class="h-2 w-2 rounded-full bg-emerald-400 shadow-[0_0_8px] shadow-emerald-400/70"></span><span class="font-mono text-xs text-emerald-300">Device <?= htmlspecialchars($host) ?> is reachable</span></div>
          <p class="mt-2 font-mono text-[11px] text-steel-500">2 probes sent · 2 responses · link OK</p>
        <?php else: ?>
          <p class="font-mono text-[11px] uppercase tracking-[0.15em] text-steel-500 mb-2">Device response</p>
          <pre class="font-mono text-xs text-steel-300 overflow-x-auto whitespace-pre-wrap"><?= htmlspecialchars((string)$out) ?></pre>
        <?php endif; ?>
      </div>
    </div>
  </div>
<?php require __DIR__ . '/inc/foot.php';

<?php
session_start();

// === CHAIN GATE (no default credentials here) ================================
// The operations portal requires a valid operator credential. There are NO
// default creds: the player signs in with the AetherIndustrial operations-portal
// credential LEAKED on the bank's Grafana operations panel (obj-01) -> aops_svc. This login
// is only a GATE; the real weakness is the OS command injection in the diagnostics
// console (consola.php) -> obj-03 = the SINGLE foothold for the whole chain.
$OPERATORS = [
    'aops_svc' => 'Aether-Ops-77!2024',
];
// =============================================================================

$error = '';
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    $u = $_POST['operator'] ?? '';
    $p = $_POST['password'] ?? '';
    if (isset($OPERATORS[$u]) && hash_equals($OPERATORS[$u], (string)$p)) {
        $_SESSION['op'] = $u;
        header('Location: /consola.php');
        exit;
    }
    $error = 'Access denied. Invalid operator credentials.';
}

$PAGE_TITLE = 'Operator sign-in';
require __DIR__ . '/inc/head.php';
?>
  <div class="max-w-md mx-auto">
    <div class="rounded-lg border border-steel-800 bg-steel-950 p-8">
      <p class="font-mono text-xs uppercase tracking-[0.2em] text-safety-400">// Operations portal</p>
      <h1 class="mt-3 font-display text-2xl font-bold text-white">Operator sign-in</h1>
      <p class="mt-1 text-sm text-steel-400">Restricted to authorised operations staff.</p>

      <?php if ($error): ?>
      <p class="mt-4 rounded border border-rose-500/40 bg-rose-500/10 text-rose-300 text-sm font-mono px-3.5 py-2.5"><?= htmlspecialchars($error) ?></p>
      <?php endif; ?>

      <form method="post" action="/login.php" class="mt-6 space-y-4 font-mono">
        <div>
          <label for="operator" class="block text-xs uppercase tracking-wider text-steel-400 mb-1.5">Operator ID</label>
          <input id="operator" name="operator" type="text" autocomplete="off" placeholder="operator ID"
                 class="w-full rounded border border-steel-700 bg-black/40 px-3.5 py-2.5 text-sm text-steel-100 focus:outline-none focus:ring-2 focus:ring-safety-500 focus:border-safety-500" />
        </div>
        <div>
          <label for="password" class="block text-xs uppercase tracking-wider text-steel-400 mb-1.5">Password</label>
          <input id="password" name="password" type="password" placeholder="••••••••"
                 class="w-full rounded border border-steel-700 bg-black/40 px-3.5 py-2.5 text-sm text-steel-100 focus:outline-none focus:ring-2 focus:ring-safety-500 focus:border-safety-500" />
        </div>
        <button type="submit" class="w-full rounded bg-safety-500 py-2.5 text-sm font-semibold text-steel-950 hover:bg-safety-400 transition-colors">Sign in</button>
      </form>
    </div>
  </div>
<?php require __DIR__ . '/inc/foot.php';

<?php
session_start();
require __DIR__ . '/db.php';

$error = '';

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    $mem = $_POST['member'] ?? '';
    $pw  = $_POST['password'] ?? '';
    // Parameterised on purpose: the member login is NOT injectable. It is a GATE:
    // the player signs in with the member credential LEAKED from the co-hosted
    // bank's Grafana panel (member MS-900001, obj-01). Medisync's own weakness is
    // the report IDOR (obj-02), an optional side objective.
    $stmt = $mysqli->prepare("SELECT id, member_id, nombre FROM miembros WHERE member_id = ? AND password = ? LIMIT 1");
    $stmt->bind_param('ss', $mem, $pw);
    $stmt->execute();
    $res = $stmt->get_result();
    if ($res && $row = $res->fetch_assoc()) {
        $_SESSION['mid']       = (int)$row['id'];
        $_SESSION['member_id'] = $row['member_id'];
        $_SESSION['nombre']    = $row['nombre'];
        header('Location: /portal.php');
        exit;
    }
    $error = 'Invalid member ID or password.';
}

$PAGE_TITLE = 'Member sign-in';
require __DIR__ . '/inc/head.php';
?>
  <div class="max-w-md mx-auto">
    <div class="rounded-3xl bg-teal-50 ring-1 ring-teal-100 p-8">
      <h1 class="font-display text-2xl font-extrabold text-slate-900">Member sign-in</h1>
      <p class="mt-1 text-sm text-slate-500">Secure access to your health area.</p>

      <?php if ($error): ?>
      <p class="mt-4 rounded-xl bg-red-50 border border-red-200 text-red-700 text-sm px-3.5 py-2.5"><?= htmlspecialchars($error) ?></p>
      <?php endif; ?>

      <form method="post" action="/login.php" class="mt-6 space-y-4">
        <div>
          <label for="member" class="block text-sm font-medium text-slate-700 mb-1.5">Member ID</label>
          <input id="member" name="member" type="text" autocomplete="off" placeholder="MS-000000"
                 class="w-full rounded-xl border border-slate-200 bg-white px-3.5 py-2.5 text-sm focus:outline-none focus:ring-2 focus:ring-teal-500 focus:border-teal-500" />
        </div>
        <div>
          <label for="password" class="block text-sm font-medium text-slate-700 mb-1.5">Password</label>
          <input id="password" name="password" type="password" placeholder="••••••••"
                 class="w-full rounded-xl border border-slate-200 bg-white px-3.5 py-2.5 text-sm focus:outline-none focus:ring-2 focus:ring-teal-500 focus:border-teal-500" />
        </div>
        <button type="submit" class="w-full rounded-xl bg-teal-600 py-3 text-sm font-semibold text-white hover:bg-teal-700 transition-colors">Sign in</button>
      </form>

      <div class="mt-6 border-t border-teal-100 pt-5">
        <p class="text-sm text-slate-500">Access is restricted to registered Medisync members. Contact your plan administrator if you are unable to sign in.</p>
      </div>
    </div>
  </div>
<?php require __DIR__ . '/inc/foot.php';

<?php
session_start();
require __DIR__ . '/db.php';
if (empty($_SESSION['mid'])) { header('Location: /login.php'); exit; }
$mid = (int)$_SESSION['mid'];

$mine = [];
if ($r = $mysqli->query("SELECT id, fecha, tipo, medico FROM informes WHERE member_id = $mid ORDER BY fecha DESC")) {
    while ($row = $r->fetch_assoc()) $mine[] = $row;
}

$PAGE_TITLE = 'My reports';
require __DIR__ . '/inc/head.php';
?>
  <div class="max-w-3xl">
    <p class="text-xs font-semibold uppercase tracking-[0.18em] text-teal-600">Member area</p>
    <h1 class="mt-2 font-display text-3xl font-extrabold text-slate-900">My medical reports</h1>
    <p class="mt-2 text-slate-500">Your clinical reports. Open a report to view the full detail.</p>

    <ul class="mt-6 divide-y divide-slate-100 rounded-3xl border border-slate-100">
      <?php foreach ($mine as $rep): ?>
      <li class="flex items-center justify-between px-6 py-4">
        <div>
          <p class="font-semibold text-slate-800"><?= htmlspecialchars($rep['tipo']) ?></p>
          <p class="text-sm text-slate-500"><?= htmlspecialchars($rep['medico']) ?> · <?= htmlspecialchars($rep['fecha']) ?></p>
        </div>
        <a href="/informe.php?id=<?= (int)$rep['id'] ?>" class="rounded-full bg-teal-600 px-4 py-2 text-sm font-semibold text-white hover:bg-teal-700">Open</a>
      </li>
      <?php endforeach; ?>
      <?php if (!$mine): ?><li class="px-6 py-5 text-slate-400 text-sm">No reports yet.</li><?php endif; ?>
    </ul>
  </div>
<?php require __DIR__ . '/inc/foot.php';

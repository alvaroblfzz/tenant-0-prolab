<?php
session_start();
require __DIR__ . '/db.php';
if (empty($_SESSION['mid'])) { header('Location: /login.php'); exit; }
$mid = (int)$_SESSION['mid'];

$mine = [];
if ($r = $mysqli->query("SELECT id, fecha, tipo, medico FROM informes WHERE member_id = $mid ORDER BY fecha DESC LIMIT 3")) {
    while ($row = $r->fetch_assoc()) $mine[] = $row;
}

$PAGE_TITLE = 'Overview';
require __DIR__ . '/inc/head.php';
?>
  <div class="mb-8">
    <p class="text-xs font-semibold uppercase tracking-[0.18em] text-teal-600">Member area</p>
    <h1 class="mt-2 font-display text-3xl font-extrabold text-slate-900">Welcome back, <?= htmlspecialchars($_SESSION['nombre']) ?></h1>
    <p class="mt-1 text-slate-500">Member <?= htmlspecialchars($_SESSION['member_id']) ?></p>
  </div>

  <div class="grid sm:grid-cols-3 gap-5">
    <a href="/informes.php" class="rounded-3xl border border-slate-100 p-6 hover:shadow-soft-hover transition-all">
      <span class="inline-flex h-11 w-11 items-center justify-center rounded-2xl bg-teal-600 text-white"><svg class="h-6 w-6" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8l-6-6Z"/><path d="M14 2v6h6M9 13h6M9 17h4"/></svg></span>
      <h2 class="mt-4 font-display text-lg font-bold text-slate-900">My medical reports</h2>
      <p class="mt-1 text-sm text-slate-500">View and download your clinical reports.</p>
    </a>
    <a href="/mensajes.php" class="rounded-3xl border border-slate-100 p-6 hover:shadow-soft-hover transition-all">
      <span class="inline-flex h-11 w-11 items-center justify-center rounded-2xl bg-teal-600 text-white"><svg class="h-6 w-6" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2Z"/></svg></span>
      <h2 class="mt-4 font-display text-lg font-bold text-slate-900">Message your doctor</h2>
      <p class="mt-1 text-sm text-slate-500">Securely message your care team.</p>
    </a>
    <div class="rounded-3xl border border-slate-100 p-6">
      <span class="inline-flex h-11 w-11 items-center justify-center rounded-2xl bg-teal-600 text-white"><svg class="h-6 w-6" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M20 7 9 18l-5-5"/></svg></span>
      <h2 class="mt-4 font-display text-lg font-bold text-slate-900">My policy</h2>
      <p class="mt-1 text-sm text-slate-500">Family plan · active · renews 2027-01.</p>
    </div>
  </div>

  <div class="mt-10">
    <div class="flex items-center justify-between">
      <h2 class="font-display text-xl font-bold text-slate-900">Recent reports</h2>
      <a href="/informes.php" class="text-sm font-semibold text-teal-700 hover:text-teal-600">View all →</a>
    </div>
    <ul class="mt-4 divide-y divide-slate-100 rounded-3xl border border-slate-100">
      <?php foreach ($mine as $rep): ?>
      <li class="flex items-center justify-between px-6 py-4">
        <div>
          <p class="font-semibold text-slate-800"><?= htmlspecialchars($rep['tipo']) ?></p>
          <p class="text-sm text-slate-500"><?= htmlspecialchars($rep['medico']) ?> · <?= htmlspecialchars($rep['fecha']) ?></p>
        </div>
        <a href="/informe.php?id=<?= (int)$rep['id'] ?>" class="text-sm font-semibold text-teal-700 hover:text-teal-600">Open →</a>
      </li>
      <?php endforeach; ?>
      <?php if (!$mine): ?><li class="px-6 py-5 text-slate-400 text-sm">No reports yet.</li><?php endif; ?>
    </ul>
  </div>
<?php require __DIR__ . '/inc/foot.php';

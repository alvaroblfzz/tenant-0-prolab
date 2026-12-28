<?php
session_start();
require __DIR__ . '/db.php';
if (empty($_SESSION['mid'])) { header('Location: /login.php'); exit; }
$mid = (int)$_SESSION['mid'];

// === INTENTIONAL WEAKNESS (IDOR / broken object-level authorization) ==========
// The report is fetched by ?id= with NO check that it belongs to the signed-in
// member. Incrementing the id walks the whole table and reveals any patient's
// confidential medical report (health data = high-impact IDOR). The page gives
// no warning: the only tell is that the patient on the report is somebody else.
$id  = isset($_GET['id']) ? (int)$_GET['id'] : 0;
$rep = null;
if ($rr = $mysqli->query("SELECT * FROM informes WHERE id = $id LIMIT 1")) $rep = $rr->fetch_assoc();
// =============================================================================

$PAGE_TITLE = 'Medical report';
require __DIR__ . '/inc/head.php';
?>
  <div class="max-w-3xl mx-auto">
    <a href="/informes.php" class="text-sm font-semibold text-teal-700 hover:text-teal-600">← Back to my reports</a>

    <?php if (!$rep): ?>
      <div class="mt-5 rounded-3xl border border-slate-100 bg-white p-8 text-slate-500">No report found for that reference.</div>
    <?php else: ?>
      <div class="mt-5 rounded-3xl border border-slate-100 bg-white shadow-soft p-7 sm:p-9">
        <div class="flex items-start justify-between gap-4">
          <div>
            <p class="text-xs font-semibold uppercase tracking-[0.18em] text-teal-600"><?= htmlspecialchars($rep['tipo']) ?></p>
            <h1 class="mt-1 font-display text-2xl font-extrabold text-slate-900"><?= htmlspecialchars($rep['paciente']) ?></h1>
            <p class="mt-1 text-sm text-slate-500"><?= htmlspecialchars($rep['medico']) ?> · <?= htmlspecialchars($rep['fecha']) ?></p>
          </div>
          <?php if ((int)$rep['confidencial'] === 1): ?>
          <span class="shrink-0 rounded-full bg-rose-100 text-rose-700 text-xs font-semibold px-3 py-1">Confidential</span>
          <?php endif; ?>
        </div>

        <div class="mt-6 rounded-2xl bg-slate-50 border border-slate-100 p-5 text-sm leading-relaxed text-slate-700 whitespace-pre-line"><?= htmlspecialchars($rep['cuerpo']) ?></div>

        <?php if ((int)$rep['flag_slot'] === 1): ?>
        <div class="mt-5 rounded-2xl border border-teal-200 bg-teal-50 px-5 py-4 text-sm text-slate-700">
          <span class="font-semibold text-slate-900">Case reference:</span>
          <code class="font-mono text-teal-700"><?= htmlspecialchars(getenv('FLAG_IDOR') ?: 'TENANT0{dev-health-idor}') ?></code>
        </div>
        <?php endif; ?>
      </div>
    <?php endif; ?>
  </div>
<?php require __DIR__ . '/inc/foot.php';

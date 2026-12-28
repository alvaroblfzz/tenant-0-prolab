<?php
session_start();
require __DIR__ . '/db.php';
if (empty($_SESSION['mid'])) { header('Location: /login.php'); exit; }
$mid = (int)$_SESSION['mid'];

if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($_POST['mensaje']) && $_POST['mensaje'] !== '') {
    // Stored parameterised (no SQLi here) — the flaw is on OUTPUT, not input.
    $stmt  = $mysqli->prepare("INSERT INTO mensajes (member_id, autor, cuerpo) VALUES (?, 'member', ?)");
    $body  = $_POST['mensaje'];
    $stmt->bind_param('is', $mid, $body);
    $stmt->execute();
    header('Location: /mensajes.php');   // POST/redirect/GET
    exit;
}

$thread = [];
if ($r = $mysqli->query("SELECT autor, cuerpo, creado FROM mensajes WHERE member_id = $mid ORDER BY id")) {
    while ($row = $r->fetch_assoc()) $thread[] = $row;
}

$PAGE_TITLE = 'Messages';
require __DIR__ . '/inc/head.php';
?>
  <div class="max-w-3xl mx-auto">
    <p class="text-xs font-semibold uppercase tracking-[0.18em] text-teal-600">Secure messaging</p>
    <h1 class="mt-2 font-display text-3xl font-extrabold text-slate-900">Message your doctor</h1>
    <p class="mt-2 text-slate-500">Your care team reads these messages during working hours.</p>

    <div class="mt-6 space-y-4">
      <?php foreach ($thread as $m): $staff = ($m['autor'] !== 'member'); ?>
      <div class="rounded-3xl border border-slate-100 bg-white p-5 <?= $staff ? 'ring-1 ring-teal-100 bg-teal-50/40' : '' ?>">
        <div class="flex items-center justify-between">
          <p class="text-sm font-semibold <?= $staff ? 'text-teal-700' : 'text-slate-900' ?>"><?= $staff ? 'Care team' : htmlspecialchars($_SESSION['nombre']) ?></p>
          <p class="text-xs text-slate-400"><?= htmlspecialchars($m['creado']) ?></p>
        </div>
        <?php /* === INTENTIONAL WEAKNESS (stored XSS), a finding with no flag =====
                 The message body is rendered WITHOUT escaping, so a <script> in a
                 member's message runs in the browser of whoever opens the thread.
                 (Author/date ARE escaped; only the body is unsafe.) Nobody browses
                 the lab's sites, so it is a finding for the report, not a way in. */ ?>
        <div class="mt-2 text-sm leading-relaxed text-slate-700"><?= $m['cuerpo'] ?></div>
      </div>
      <?php endforeach; ?>
      <?php if (!$thread): ?><p class="rounded-3xl border border-slate-100 bg-white p-6 text-slate-400 text-sm">No messages yet. Start a conversation with your care team below.</p><?php endif; ?>
    </div>

    <form method="post" action="/mensajes.php" class="mt-6 rounded-3xl border border-slate-100 bg-white shadow-soft p-6">
      <label class="block text-sm font-medium text-slate-700 mb-2">New message to your care team</label>
      <textarea name="mensaje" rows="3" required class="w-full rounded-xl border border-slate-200 px-3.5 py-2.5 text-sm focus:outline-none focus:ring-2 focus:ring-teal-500 focus:border-teal-500" placeholder="Describe your symptoms or question…"></textarea>
      <button type="submit" class="mt-4 rounded-xl bg-teal-600 px-6 py-2.5 text-sm font-semibold text-white hover:bg-teal-700 transition-colors">Send message</button>
    </form>
  </div>
<?php require __DIR__ . '/inc/foot.php';

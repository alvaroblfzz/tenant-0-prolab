<?php /* AetherIndustrial operations-portal chrome. Styled with the vendored /assets/app.css. */ ?>
<!DOCTYPE html>
<html lang="en" class="scroll-smooth">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title><?= htmlspecialchars($PAGE_TITLE ?? 'Operations portal') ?> · AetherIndustrial</title>
  <link rel="stylesheet" href="/assets/app.css">
</head>
<body class="min-h-screen flex flex-col bg-steel-950 font-sans text-steel-200 antialiased">
  <div class="bg-black/60 border-b border-steel-800 text-xs font-mono text-steel-300">
    <div class="max-w-6xl mx-auto px-4 sm:px-6 h-9 flex items-center justify-between">
      <p class="flex items-center gap-2"><span class="h-2 w-2 rounded-full bg-emerald-400 shadow-[0_0_8px] shadow-emerald-400/70"></span> SYSTEM STATUS: OPERATIONAL</p>
      <p class="hidden md:block">SCADA uplink: secure</p>
    </div>
  </div>
  <header class="sticky top-0 z-30 bg-steel-950/90 backdrop-blur border-b border-steel-800">
    <div class="max-w-6xl mx-auto px-4 sm:px-6 py-3 sm:py-0 sm:h-20 flex flex-wrap items-center justify-between gap-x-6 gap-y-3">
      <a href="<?= !empty($_SESSION['op']) ? '/consola.php' : '/' ?>" class="flex items-center gap-3">
        <span class="inline-flex h-11 w-11 items-center justify-center rounded bg-safety-500 text-steel-950"><svg class="h-6 w-6" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 2v3M12 19v3M2 12h3M19 12h3M5 5l2 2M17 17l2 2M19 5l-2 2M7 17l-2 2"/><circle cx="12" cy="12" r="3.5"/></svg></span>
        <span class="leading-tight">
          <span class="block font-display text-xl font-bold tracking-tight text-white">AETHER<span class="text-safety-500">INDUSTRIAL</span></span>
          <span class="block text-[11px] font-mono uppercase tracking-[0.12em] text-steel-400">Operations portal</span>
        </span>
      </a>
      <?php if (!empty($_SESSION['op'])): ?>
      <nav class="w-full sm:w-auto flex items-center justify-between sm:justify-end gap-5 text-sm font-mono text-steel-300">
        <a href="/consola.php" class="hover:text-white">Console</a>
        <span class="hidden sm:inline text-steel-500">operator: <span class="text-safety-400"><?= htmlspecialchars($_SESSION['op']) ?></span></span>
        <a href="/logout.php" class="rounded bg-safety-500 px-4 py-2 font-semibold text-steel-950 hover:bg-safety-400">Sign out</a>
      </nav>
      <?php endif; ?>
    </div>
  </header>
  <main class="flex-1 w-full max-w-6xl mx-auto px-4 sm:px-6 py-10">

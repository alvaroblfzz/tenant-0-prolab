<?php /* Medisync Salud member-area chrome. Styled with the vendored /assets/app.css. */ ?>
<!DOCTYPE html>
<html lang="en" class="scroll-smooth">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title><?= htmlspecialchars($PAGE_TITLE ?? 'Member area') ?> · Medisync Salud</title>
  <link rel="stylesheet" href="/assets/app.css">
</head>
<body class="min-h-screen flex flex-col bg-white font-sans text-slate-700 antialiased">
  <div class="bg-teal-900 text-teal-50/90 text-xs">
    <div class="max-w-6xl mx-auto px-4 sm:px-6 h-9 flex items-center justify-between">
      <p class="flex items-center gap-2"><span class="h-1.5 w-1.5 rounded-full bg-teal-300"></span> 24/7 nurse line · In an emergency, call 112</p>
      <p class="hidden sm:block">Secure member portal</p>
    </div>
  </div>
  <header class="sticky top-0 z-30 bg-white/95 backdrop-blur border-b border-slate-100">
    <div class="max-w-6xl mx-auto px-4 sm:px-6 py-3 sm:py-0 sm:h-20 flex flex-wrap items-center justify-between gap-x-6 gap-y-3">
      <a href="<?= !empty($_SESSION['mid']) ? '/portal.php' : '/' ?>" class="flex items-center gap-2.5">
        <span class="inline-flex h-11 w-11 items-center justify-center rounded-2xl bg-teal-500 text-white">
          <svg class="h-6 w-6" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 12h3l2 5 4-12 2 7h4"/></svg>
        </span>
        <span class="leading-tight">
          <span class="block font-display text-xl font-extrabold tracking-tight text-slate-900">Medisync<span class="text-teal-600"> Salud</span></span>
          <span class="block text-[11px] text-slate-400">Member portal</span>
        </span>
      </a>
      <?php if (!empty($_SESSION['mid'])): ?>
      <nav class="w-full sm:w-auto flex items-center justify-between sm:justify-end gap-4 sm:gap-6 text-sm font-semibold text-slate-600">
        <a href="/portal.php" class="hover:text-teal-700">Overview</a>
        <a href="/informes.php" class="hover:text-teal-700">My reports</a>
        <a href="/mensajes.php" class="hover:text-teal-700">Messages</a>
        <span class="hidden sm:inline text-slate-400 font-normal"><?= htmlspecialchars($_SESSION['nombre'] ?? '') ?></span>
        <a href="/logout.php" class="rounded-full bg-teal-600 px-4 py-2 text-white hover:bg-teal-700">Sign out</a>
      </nav>
      <?php endif; ?>
    </div>
  </header>
  <main class="flex-1 w-full max-w-6xl mx-auto px-4 sm:px-6 py-10">

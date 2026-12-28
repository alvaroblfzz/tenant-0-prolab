/* Tenant 0 · scoreboard
   - Expands the hints.
   - Submits the flag to the server (submit.php); the key does NOT live in the client.
   - Marks objectives as completed and stores progress in this browser.
   - Tracks the machines (ProLab view): owned once all their flags are in.
   - Toggles between light and dark theme.
   No dependencies. Progress is saved in localStorage (per browser). */

(() => {
  'use strict';

  /* ---- Hints ------------------------------------------------------------- */

  document.querySelectorAll('.objetivo__pista-boton').forEach((boton) => {
    const panel = document.getElementById(boton.getAttribute('aria-controls'));

    boton.addEventListener('click', () => {
      const abrir = boton.getAttribute('aria-expanded') !== 'true';
      boton.setAttribute('aria-expanded', String(abrir));
      panel.hidden = !abrir;
    });
  });

  /* ---- Progress ---------------------------------------------------------- */

  const objetivos = [...document.querySelectorAll('.objetivo')];
  const total = objetivos.length;

  const progresoNum = document.getElementById('progreso-num');
  const progresoBarra = document.getElementById('progreso-barra');
  const progresoRelleno = document.getElementById('progreso-relleno');

  const CLAVE_PROGRESO = 'purplelab-progreso';

  /* Machines (ProLab view): a machine is owned when all its objectives are. */
  const maquinas = [...document.querySelectorAll('.maquina')];
  const maquinasNum = document.getElementById('maquinas-num');
  const ESTADO_MAQUINA = { pendiente: 'Pending', 'en-curso': 'In progress', conseguida: 'Owned' };

  function actualizarMaquinas() {
    let propias = 0;
    maquinas.forEach((maquina) => {
      const ids = maquina.dataset.objetivos.split(' ');
      const hechas = ids.filter((id) => {
        const objetivo = document.getElementById(id);
        return objetivo && objetivo.dataset.estado === 'conseguida';
      }).length;
      const estado = hechas === ids.length ? 'conseguida' : (hechas > 0 ? 'en-curso' : 'pendiente');

      maquina.dataset.estado = estado;
      maquina.querySelector('.maquina__hechas').textContent = hechas;
      maquina.querySelector('.estado__texto').textContent = ESTADO_MAQUINA[estado];
      maquina.querySelector('.estado__icono use')
        .setAttribute('href', estado === 'conseguida' ? '#ico-conseguida' : '#ico-pendiente');
      if (estado === 'conseguida') propias += 1;
    });
    if (maquinasNum) maquinasNum.textContent = propias;
  }

  /* The machine an objective lives on, or null. */
  function maquinaDe(idObjetivo) {
    return maquinas.find((m) => m.dataset.objetivos.split(' ').includes(idObjetivo)) || null;
  }

  function leerProgreso() {
    try {
      const datos = JSON.parse(localStorage.getItem(CLAVE_PROGRESO));
      return Array.isArray(datos) ? datos : [];
    } catch (e) {
      return [];
    }
  }

  function guardarProgreso(ids) {
    try {
      localStorage.setItem(CLAVE_PROGRESO, JSON.stringify([...new Set(ids)]));
    } catch (e) { /* no storage: progress will not persist */ }
  }

  function actualizarProgreso() {
    const hechas = objetivos.filter((o) => o.dataset.estado === 'conseguida').length;

    progresoNum.textContent = hechas;
    progresoRelleno.style.width = `${(hechas / total) * 100}%`;
    progresoBarra.setAttribute('aria-valuenow', hechas);
    progresoBarra.setAttribute('aria-valuetext', `${hechas} of ${total} flags`);
    actualizarMaquinas();
  }

  /* persistir === false when restoring from localStorage (does not rewrite). */
  function marcarConseguida(objetivo, persistir) {
    objetivo.dataset.estado = 'conseguida';
    objetivo.querySelector('.estado__texto').textContent = 'Completed';
    objetivo.querySelector('.estado__icono use').setAttribute('href', '#ico-conseguida');
    actualizarProgreso();

    if (persistir !== false) {
      const ids = leerProgreso();
      ids.push(objetivo.id);
      guardarProgreso(ids);
    }
  }

  function restaurarProgreso() {
    leerProgreso().forEach((id) => {
      const objetivo = document.getElementById(id);
      if (objetivo) marcarConseguida(objetivo, false);
    });
    actualizarProgreso();
  }

  restaurarProgreso();

  /* ---- Flag submission --------------------------------------------------- */

  const formulario = document.getElementById('envio-form');
  const campo = document.getElementById('flag');
  const boton = formulario.querySelector('button[type="submit"]');
  const aviso = document.getElementById('envio-estado');
  const avisoTexto = document.getElementById('envio-estado-texto');
  const avisoIcono = document.getElementById('envio-estado-icono');

  const ICONOS = { ok: '#ico-conseguida', error: '#ico-error', info: '#ico-info' };

  function mostrarAviso(tipo, mensaje) {
    aviso.dataset.tipo = tipo;
    avisoIcono.setAttribute('href', ICONOS[tipo]);
    aviso.hidden = false;
    campo.setAttribute('aria-invalid', String(tipo === 'error'));

    // Clearing and rewriting makes the screen reader announce a message even
    // when it is identical to the previous one.
    avisoTexto.textContent = '';
    requestAnimationFrame(() => { avisoTexto.textContent = mensaje; });
  }

  /* Asks the server whether the flag is valid. Returns { ok, objetivo }.
     The flag list lives only on the backend; the client never sees it. */
  async function validarEnServidor(valor) {
    const respuesta = await fetch('submit.php', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ flag: valor }),
    });
    if (!respuesta.ok) throw new Error('http ' + respuesta.status);
    return respuesta.json();
  }

  formulario.addEventListener('submit', async (evento) => {
    evento.preventDefault();

    const valor = campo.value.trim();
    if (!valor) {
      mostrarAviso('error', 'Enter a flag before submitting.');
      campo.focus();
      return;
    }

    boton.disabled = true;
    try {
      const datos = await validarEnServidor(valor);

      if (!datos || !datos.ok) {
        mostrarAviso('error', 'Incorrect flag. Check that it uses the TENANT0{...} format and submit it again.');
        campo.focus();
        campo.select();
        return;
      }

      const objetivo = document.getElementById(datos.objective);
      if (!objetivo) {
        mostrarAviso('ok', 'Correct flag.');
        campo.value = '';
        return;
      }

      const numero = objetivo.querySelector('.objetivo__num').textContent;
      const titulo = objetivo.querySelector('.objetivo__titulo span:last-child').textContent;

      if (objetivo.dataset.estado === 'conseguida') {
        mostrarAviso('info', `Flag ${numero} was already submitted.`);
        campo.value = '';
        return;
      }

      marcarConseguida(objetivo, true);
      const maquina = maquinaDe(objetivo.id);
      const propia = maquina && maquina.dataset.estado === 'conseguida'
        ? ` Machine ${maquina.querySelector('.maquina__nombre').textContent} owned.`
        : '';
      mostrarAviso('ok', `Correct flag. Objective ${numero} completed: ${titulo}.${propia}`);
      campo.value = '';
    } catch (e) {
      mostrarAviso('error', 'Could not reach the server. Please try again.');
    } finally {
      boton.disabled = false;
    }
  });

  /* ---- Light / dark theme ------------------------------------------------ */

  const raiz = document.documentElement;
  const interruptor = document.getElementById('tema');
  const sistemaOscuro = window.matchMedia('(prefers-color-scheme: dark)');

  const temaActual = () => raiz.dataset.theme || (sistemaOscuro.matches ? 'dark' : 'light');
  const sincronizar = () => interruptor.setAttribute('aria-checked', String(temaActual() === 'dark'));

  interruptor.hidden = false;
  sincronizar();
  sistemaOscuro.addEventListener('change', sincronizar);

  interruptor.addEventListener('click', () => {
    const nuevo = temaActual() === 'dark' ? 'light' : 'dark';
    raiz.dataset.theme = nuevo;
    try { localStorage.setItem('purplelab-tema', nuevo); } catch (e) { /* no storage */ }
    sincronizar();
  });
})();

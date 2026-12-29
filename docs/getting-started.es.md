# Primeros pasos — instalar, levantar y jugar Tenant 0 (lite)

*[English version](getting-started.md)*

Esta guía te lleva desde un ordenador limpio hasta jugar la cadena de ataque
completa. En tu ordenador **solo se instalan VirtualBox (o VMware) y Vagrant**; todo lo demás (Ansible incluido) se instala y se ejecuta dentro del lab.
Basta con **un doble clic** (o un comando) y los scripts te dicen en cada momento qué pasa y qué
hacer si algo falla.

> ⚠️ Tenant 0 es **vulnerable a propósito**. Úsalo solo en tu ordenador, en las
> redes virtuales aisladas que crea. No expongas sus VMs a Internet ni a una red
> compartida.

**Tiempo:** unos 10 minutos de trabajo tuyo y de 1 a 3 horas de descarga y
configuración desatendida (la primera vez).

---

## Índice

1. [Qué vas a montar](#1-qué-vas-a-montar)
2. [¿Me vale mi ordenador?](#2-me-vale-mi-ordenador)
3. [Ruta rápida (un solo paso)](#3-ruta-rápida-un-solo-paso)
4. [Qué hace cada paso](#4-qué-hace-cada-paso)
5. [Comprobar que todo funciona](#5-comprobar-que-todo-funciona)
6. [Preparar tu atacante (Kali)](#6-preparar-tu-atacante-kali)
7. [Jugar](#7-jugar)
8. [Uso diario: parar, retomar, resetear](#8-uso-diario-parar-retomar-resetear)
9. [Si algo falla](#9-si-algo-falla)
10. [Instalación manual (sin scripts)](#10-instalación-manual-sin-scripts)
11. [Para quien desarrolla el lab](#11-para-quien-desarrolla-el-lab)
12. [Preguntas frecuentes](#12-preguntas-frecuentes)

---

## 1. Qué vas a montar

Cinco máquinas virtuales en redes aisladas que forman una pequeña empresa: un
dominio de Active Directory, un servidor de ficheros, un servidor web con
contenedores, un puesto de trabajo y un firewall.

![Mapa de red de Tenant 0: todas las máquinas del lab, por red](img/network-map.svg)

El mapa enseña el lab como lo hace el scoreboard, máquina a máquina: el servidor web
lleva varias en contenedores, y las de línea discontinua solo existen en el perfil
`extended`. En el perfil por defecto, lite, son cinco VMs:

```
                 TÚ (Kali)  10.50.0.100
                      │  edge 10.50.0.0/24
                 ┌────┴────┐
                 │  GW01   │  router + firewall + scoreboard (:8090)
                 └┬──┬──┬──┘
     dmz          │  │  │
  10.10.50.0/24 ──┘  │  └── users 10.10.20.0/24
     WEB01           │        WS01 (Windows 10)
   servers           │
  10.10.10.0/24 ─────┘
     DC01 (controlador de dominio)
     FS01 (servidor de ficheros)
```

| VM | Qué es | IP | RAM |
|---|---|---|---|
| `gw01` | Router/firewall (nftables), scoreboard de flags y el "cerebro" que configura el lab | `.1` en cada red | 2 GB |
| `web01` | Ubuntu + Docker: el nodo de hosting compartido (webs de cliente, la web del proveedor, una BD de tenant) | `10.10.50.10` | 4 GB |
| `dc01` | Windows Server, dominio `corp.purplelab.internal` | `10.10.10.10` | 4 GB |
| `ws01` | Windows 10, puesto de un empleado, unido al dominio | `10.10.20.101` | 4 GB |
| `fs01` | Windows Server, servidor de ficheros (shares de despliegue y de copias), unido al dominio | `10.10.10.30` | 3 GB |

Como jugador solo entras por la web (GW01 reenvía los puertos 80 y 3000 a WEB01). Al
resto se llega pivotando. Hay **13 objetivos** (17 en el perfil extended) con
flags **aleatorias en cada despliegue**.

---

## 2. ¿Me vale mi ordenador?

| | Mínimo | Recomendado |
|---|---|---|
| CPU | x86-64 (Intel/AMD), 4 núcleos, virtualización activada | 8 núcleos o más |
| RAM | 22 GB (17 GB son para las VMs) | 32 GB (sitio para tu Kali) |
| Disco libre | 105 GB la primera vez (25 GB de descargas + ~80 GB del lab) | 140 GB en SSD |
| Internet | Necesario la primera vez (~25 GB de descargas) | |
| Sistema | Windows 10/11, Linux (Ubuntu/Debian u otras), macOS Intel | |

**No funciona** en Mac con Apple Silicon (M1–M4): las VMs Windows son x86-64.

No hace falta que lo compruebes a mano: `check` lo hace por ti y te dice qué falta.

---

## 3. Ruta rápida (un solo paso)

Un solo comando, `install`, hace cuatro pasos seguidos. Cada uno se puede lanzar
también por separado, y todos se pueden repetir: lo que ya está hecho se salta.

```mermaid
flowchart LR
  S["<b>setup</b><br/>instala VirtualBox<br/>y Vagrant"] --> C["<b>check</b><br/>¿este ordenador<br/>da la talla?"]
  C --> U["<b>up</b><br/>descarga las imágenes,<br/>crea y configura<br/>las cinco VMs"]
  U --> V["<b>verify</b><br/>comprueba cada<br/>capa del lab"]
  V --> P(["<b>Listo</b><br/>conecta tu Kali<br/>y a jugar"])
```

### Windows: doble clic

1. Descarga el lab: en GitHub, botón **Code → Download ZIP**, y descomprímelo (por
   ejemplo en `C:\tenant0`).
2. Entra en la carpeta y haz **doble clic en `INSTALL.cmd`**.

Eso es todo. Se abre una ventana que:

1. instala VirtualBox y Vagrant si no los tienes (Windows te pedirá permisos de
   administrador: pulsa **Sí**);
2. comprueba que tu PC sirve y, si falta algo, te dice qué hacer;
3. descarga y monta el lab (1–3 horas la primera vez, sin tocar nada): primero las
   tres imágenes de las VMs, y solo después las VMs, una detrás de otra;
4. comprueba que todo funciona y te explica cómo jugar.

No cierres esa ventana hasta que termine: cerrarla corta el montaje. Si se para por
algo (por ejemplo, falta disco), arréglalo y vuelve a hacer doble clic: sigue donde
se quedó.

> Si Windows muestra *"Windows protegió su PC"* al abrir `INSTALL.cmd` (pasa con
> ficheros descargados de Internet), pulsa **Más información → Ejecutar de todas
> formas**.

**Por comandos** (lo mismo, en PowerShell dentro de la carpeta):

```powershell
.\lab.cmd install   # todo en un paso
.\lab.cmd info      # cómo conectarte y jugar (cuando quieras volver a verlo)
```

(`lab.cmd` y `lab.ps1` aceptan los mismos comandos; `lab.cmd` funciona aunque
PowerShell tenga los scripts bloqueados, que es lo normal en un PC nuevo.)

### Linux o macOS (Intel)

```bash
./lab.sh install     # instala VirtualBox y Vagrant, monta el lab y lo comprueba
./lab.sh info        # cómo conectarte y jugar
```

### Usar VMware en vez de VirtualBox

VirtualBox es la opción por defecto y la más probada. Si ya usas VMware Workstation, el
lab también puede ir ahí, en **Windows y Linux**. Mismas máquinas, mismos objetivos.

> El lab lite se ha montado desde cero en VMware (Windows 11, Workstation 26) y se ha
> jugado ahí del primer escaneo a la última flag. En un Linux todavía no se ha montado:
> si algo falla, abre un issue con el log de `logs/`.

1. Instala **VMware Workstation Pro**, cualquier versión desde la 17.5 (gratis, en la web
   de Broadcom, que pide una cuenta).
2. Windows: doble clic en **`INSTALL-VMWARE.cmd`**. Linux: `./lab.sh install vmware`.
   Instala Vagrant y las dos piezas que necesita para manejar VMware (la *Vagrant VMware
   Utility* y un plugin, las dos gratis), y después monta y comprueba el lab como siempre.

A partir de ahí todos los comandos son los mismos: el lab recuerda que va en VMware. Ten
en cuenta:

- **Un hipervisor por carpeta.** Para pasar un lab de uno a otro, haz antes `destroy` o
  descomprime una segunda copia.
- **El scoreboard tiene otra dirección desde tu ordenador**: no `127.0.0.1`, sino la de
  GW01, que te enseña `info`. Desde la Kali es la misma de siempre.
- **Puedes actualizar VMware sin miedo.** Si al hacerlo Vagrant deja de verlo, `up` y
  `start` lo detectan y lo arreglan (Windows te pide permiso).
- **No lo enciendas a la vez que el lab de VirtualBox**: no hay RAM para los dos.
- **Las máquinas del lab no salen en la biblioteca de VMware.** Vagrant las guarda dentro
  de la carpeta del lab y las enciende en segundo plano, sin ventana. `status` las lista.

### Todos los comandos

En Windows escribe `.\lab.ps1 <comando>`; en Linux/macOS, `./lab.sh <comando>`.

| Comando | Para qué |
|---|---|
| `install` | Todo en un paso: `setup` + `up` + `verify` (es lo que hace `INSTALL.cmd`) |
| `setup` | Instala VirtualBox y Vagrant (`setup vmware`: el soporte de Vagrant para VMware). Se puede repetir sin problema |
| `check` | Comprueba que el ordenador está listo. No cambia nada |
| `up` | Crea y configura el lab. Si falla, te explica por qué; repítelo y continúa: crea las máquinas que faltan y repite la configuración hasta que termine una vez |
| `verify` | Comprueba capa por capa que todo funciona |
| `info` | Direcciones, cómo conectar la Kali, credenciales |
| `kali "<VM>"` | Conecta tu VM de Kali a la red del lab |
| `snapshot` / `reset` | Guarda el estado limpio / vuelve a él |
| `stop` / `start` / `status` | Apaga, enciende, mira qué está encendido |
| `provision` | Repite la configuración (es seguro repetirla) |
| `diagnose <log>` | Explica un fallo a partir de su log (`logs/`) |
| `destroy` | Borra las VMs del lab (pide confirmación) |

---

## 4. Qué hace cada paso

### `setup`

Instala lo único que el lab necesita en tu ordenador:

| Herramienta | Para qué | Versión probada |
|---|---|---|
| **VirtualBox** | Ejecuta las VMs | 7.2.22 |
| **Vagrant** | Crea las VMs y sus redes a partir del `Vagrantfile` | 2.4.9 |

En Windows usa `winget`; en Ubuntu/Debian, los repositorios oficiales de Oracle y
HashiCorp; en macOS, Homebrew. Si VirtualBox tiene VMs rotas (`<inaccessible>`),
te ofrece quitarlas de la lista sin borrar sus ficheros (Vagrant falla si las
encuentra).

Con `setup vmware` no toca VirtualBox: instala Vagrant, la Vagrant VMware Utility 1.0.24
y el plugin `vagrant-vmware-desktop`. VMware Workstation lo instalas tú. Con la 26H1 o
posterior en Windows, copia además unos pocos ajustes de VMware a la parte del registro
donde esa utilidad los busca; sin eso, Vagrant dice que VMware no está instalado.

**¿Y Ansible?** No hace falta en tu ordenador. GW01, que está conectado a todas las
redes del lab, se convierte en el controlador: instala Ansible dentro de sí mismo y
configura el resto de máquinas desde dentro. Por eso en Windows **no necesitas
WSL**.

### `check`

Revisa RAM, disco, virtualización, VirtualBox, Vagrant, VMs rotas e Internet.
Cada `[X]` viene con una línea `->` que dice exactamente cómo arreglarlo:

```
> Hardware
  [OK] x86-64 CPU
  [OK] RAM: 62 GB (need 22)
  [OK] Free disk on C: 130 GB (need 105)
  [OK] Hardware virtualization enabled
> Tools
  [OK] VirtualBox 7.2.22
  [OK] No broken VMs registered in VirtualBox
  [OK] Vagrant 2.4.9
  [OK] All good: this PC is ready for Tenant 0.
```

> **Windows con Hyper-V activo** (lo activan WSL2, Docker Desktop, Windows Sandbox
> o la seguridad basada en virtualización): VirtualBox funciona, pero más lento.
> `check` te avisa y el lab se adapta solo (1 vCPU por VM, más tiempo de arranque,
> ajustes para Windows). Si quieres la máxima velocidad y no usas WSL2/Docker, puedes
> apagarlo: `bcdedit /set hypervisorlaunchtype off` (como administrador) y reiniciar
> (`auto` lo vuelve a encender).

### `up`

Primero repite el `check`; si falta algo, se para antes de empezar. Luego:

1. **Descarga las cajas** (solo la primera vez): Ubuntu (~0,6 GB), Windows Server
   (~12 GB), Windows 10 (~10 GB).
2. **Crea las VMs** como *clones enlazados* de esas cajas (segundos y poco disco) y
   las arranca: `web01` → `dc01` → `ws01` → `fs01` → `gw01`.
3. **GW01 se prepara como controlador**: instala Ansible y lo necesario (líneas
   `[controller]`).
4. **Ansible lo configura todo** desde GW01, por capas: rutas y firewall →
   DC01 toma su nombre y se promueve a controlador de dominio → usuarios y grupos de
   la empresa → WS01 y FS01 entran en el dominio → contenedores y scoreboard →
   vulnerabilidades.

Quién hace qué, en orden. Tu ordenador solo crea las VMs; a partir de ahí GW01
configura el lab desde dentro:

```mermaid
sequenceDiagram
    autonumber
    participant PC as Tu ordenador<br/>(lab up, Vagrant)
    participant GW as GW01<br/>(el controlador)
    participant VM as WEB01, DC01,<br/>WS01, FS01
    Note over PC: check, y descarga de las tres<br/>imágenes (solo la primera vez)
    PC->>VM: las crea y las arranca, una tras otra
    PC->>GW: crea y arranca GW01, la última
    PC->>GW: instala Ansible dentro de GW01
    GW->>VM: rutas y firewall
    GW->>VM: DC01 pasa a ser el controlador de dominio
    GW->>VM: usuarios, grupos y cuentas de servicio
    GW->>VM: WS01 y FS01 entran en el dominio
    GW->>VM: contenedores web (y el scoreboard en GW01)
    GW->>VM: las vulnerabilidades y las flags de este lab
    GW->>VM: contraseñas aleatorias en las cuentas de gestión
    GW-->>PC: Tenant 0 is up
```

Puedes dejarlo solo. Todo queda guardado en `logs/up-<fecha>.log`. Los avisos
sobre IPs que acaban en `.1` son normales (GW01 es el router del lab).

**Cuando termina bien**, verás `Tenant 0 is up` y el resumen de `info`.

**Si se para a medias**, verás algo así:

```
> What went wrong
  [X]  A VM did not finish booting in time
         -> Run: .\lab.ps1 check
         -> Very slow PC? Give boot even more time: set PTL_BOOT_TIMEOUT=2700 and run: .\lab.ps1 up

       Full log: C:\...\logs\up-20261213-151200.log
       Nothing is lost: fix the cause and run the same command again - finished steps are skipped.
```

Haz lo que dicen las flechas y vuelve a lanzar `up`: no empieza de cero.

**Lab más grande:** perfil `extended` (añade DC02, WS02, MSSQL01 y BKP01; ~38 GB de
RAM): `$env:PROFILE='extended'; .\lab.ps1 up` en Windows, `PROFILE=extended ./lab.sh up`
en Linux/macOS. Es experimental: esas cuatro máquinas aún no han pasado por un
despliegue completo en vivo.

---

## 5. Comprobar que todo funciona

```
.\lab.ps1 verify     (Windows)        ./lab.sh verify     (Linux/macOS)
```

```
== Checking every layer ==
  ✔ dc01 reachable from the controller
  ✔ fs01 reachable from the controller
  ✔ gw01 reachable from the controller
  ✔ web01 reachable from the controller
  ✔ ws01 reachable from the controller
  ✔ GW01 firewall (nftables) loaded
  ✔ Scoreboard running on GW01
  ✔ Scoreboard can read this deployment's flag key (as www-data)
  ✔ Web containers on WEB01: 7 up (expected 7)
  ✔ WEB01 answers by name, and the bare IP redirects
  ✔ WEB01 routes the lab networks through GW01
  ✔ WEB01 answers the players' network (10.50.0.0/24)
  ✔ Foothold flag (obj-03) well formed in the Aether container
  ✔ Repo/flags NOT shared into WEB01
  ✔ SSH password logins disabled on the Linux VMs
  ✔ Windows VMs refuse the factory password 'vagrant'
  ✔ Windows members do not share the domain management password
  ✔ VMs isolated from each other on VMware's NAT network
  ✔ Domain corp.purplelab.internal on DC01
  ✔ Domain controller named DC01
  ✔ WS01 joined to the domain
  ✔ Domain DNS answers only the lab IP (10.10.10.10)
  ✔ FS01 joined to the domain
  ✔ FS01 shares Deploy and HostingBackups published
  ✔ WEB01 tenant backup job scheduled (root cron)
  ✔ WEB01 backup job reaches FS01 as svc-webbackup

  ✔ Everything works. Next: lab info
```

Esa es la salida entera de un lab sano, tomada de un montaje en VMware: 26
comprobaciones, menos de dos minutos. En VirtualBox son 25: la línea de la red NAT de
VMware no sale. La comprobación que falla sale con un `✘` y, debajo, qué hacer.

Si todo sale en verde, **guarda ya un snapshot** (`snapshot`). Así podrás volver
a este estado limpio en minutos con `reset`.

---

## 6. Preparar tu atacante (Kali)

El lab no trae máquina atacante: pones tu propia Kali. Va en una red propia con GW01,
el firewall del lab, y esa red es todo lo que ve:

```mermaid
flowchart LR
  K["<b>Tu VM de Kali</b><br/>10.50.0.100/24<br/>puerta de enlace 10.50.0.1"]
  G["<b>GW01</b> · 10.50.0.1<br/>puertos 80 y 3000:<br/>el servidor web<br/>puerto 8090: el scoreboard"]
  R["<b>El resto del lab</b><br/>solo se llega<br/>pivotando"]
  K -- "red ptl_edge<br/>interna, sin Internet" --- G
  G -- "firewall" --- R
```

1. Descarga la **imagen de Kali** para VirtualBox o VMware desde kali.org y ábrela
   (doble clic en el `.vbox` o en el `.vmx`). Mientras aún tiene Internet:
   - pon sus herramientas al día (`sudo apt update && sudo apt full-upgrade`): el dominio
     es un Windows Server 2025 y las versiones antiguas de las herramientas de Active
     Directory fallan contra él (mira [Jugar](#7-jugar));
   - instala los diccionarios de siempre, `sudo apt install seclists` (sin ellos, los de
     `/usr/share/wordlists/dirb/` bastan para este lab);
   - descarga las herramientas de Windows que pienses subir, como `RunasCs.exe`;
   - si vas a romper hashes dentro de la VM, dale a hashcat un runtime de CPU:
     `sudo apt install -y pocl-opencl-icd` (una VM no tiene GPU, y sin él hashcat se
     para con `missing OpenCL/CUDA runtime`).
2. Con la Kali **apagada**, conéctala a la red del lab:
   ```
   .\lab.ps1 kali "Kali Linux"        ./lab.sh kali "Kali Linux"
   ```
   (usa el nombre exacto de tu VM; `kali` sin nombre lista tus VMs).
   *A mano:* VirtualBox → Kali → Configuración → Red → Adaptador 1 →
   *Conectado a:* **Red interna**, *Nombre:* escribe **`ptl_edge`**.

   *En VMware:* el mismo comando, con la ventana de VMware **cerrada** (si está abierta,
   pisa el cambio). Si tu Kali no sale en la lista, pon la ruta de su `.vmx`. A mano:
   Kali → Settings → Network Adapter → **LAN segment** → `ptl_edge`.
3. Arranca la Kali y dale IP, en una terminal:
   ```bash
   sudo nmcli con add type ethernet ifname eth0 con-name ptl \
     ipv4.method manual ipv4.addresses 10.50.0.100/24 ipv4.gateway 10.50.0.1
   sudo nmcli con up ptl
   ```
4. Comprueba:
   ```bash
   ping -c 2 10.50.0.1                                          # responde GW01
   curl -s -o /dev/null -w '%{http_code}\n' http://10.50.0.1/   # 302 (el servidor web contesta)
   ```

> En esa red la Kali no tiene Internet, y es así a propósito. Si necesitas instalar
> algo, añade un segundo adaptador NAT un momento y quítalo antes de jugar.

---

## 7. Jugar

**Punto de partida:** el servidor web de una empresa, **http://10.50.0.1/**, visto desde
Internet (tu Kali). En esa red no hay DNS: cuando el servidor te mande a un nombre, apúntalo
a `10.50.0.1` en el `/etc/hosts` de la Kali. **Objetivo:** llegar a administrador del dominio.

**Scoreboard:** **http://10.50.0.1:8090/** desde la Kali (o http://127.0.0.1:8090/
desde tu ordenador; en VMware, la dirección que enseña `info`). Pega ahí cada flag que encuentres: muestra los 13 objetivos
(17 en el perfil extended) en 7 fases y guarda tu progreso en el navegador.

**Reglas:**

- Todo el lab está en alcance excepto GW01 (scoreboard y controlador): es
  infraestructura, no un objetivo. GW01 no acepta SSH desde la red de la Kali.
- No mires `soluciones/`, `.vagrant/ptl/`, los roles de Ansible ni
  `docs/scenarios.md`: contienen las respuestas, las flags de este despliegue y sus
  contraseñas.
- Nadie más usa el lab: nadie navega por las webs ni abre un enlace, así que los
  ataques del lado del cliente (XSS, phishing) no llevan a nada. Adivinar contraseñas
  tampoco: todas las credenciales se encuentran, y el dominio bloquea una cuenta tras
  unos pocos intentos fallidos.
- Cada flag tiene su camino. Cuando controlas el dominio podrías llegar a cualquier
  fichero a la fuerza (tomando la propiedad, cambiando sus permisos o leyéndolo con
  derechos de backup); una flag sacada así no cuenta. Sobre todo la última: se abre
  con la técnica de su fase, la persistencia.

**Si te atascas**, las fases van en este orden: las webs de cliente → el hosting
compartido (root en el servidor web y un primer usuario de dominio) → entrar al
dominio (un share y luego el puesto) → el puesto (otro usuario y luego SYSTEM) → el
segundo pivote (un ataque Kerberos y luego otro servidor) → control del dominio (una
cadena de ACLs) → persistencia. Cada objetivo del scoreboard tiene una pista que
puedes abrir.

**Trae herramientas al día.** El dominio corre en **Windows Server 2025** con sus
valores por defecto, como un dominio montado hoy, y dos de ellos pillan a las
herramientas antiguas:

- El controlador de dominio **exige firma LDAP**. Una herramienta que se conecta por
  LDAP sin firmar falla con `strongerAuthRequired`: actualízala o usa otra. NetExec,
  `bloodyAD`, el cliente LDAP propio de Impacket (0.13 o posterior) y
  `bloodhound-python` 1.9 o posterior firman. En el perfil lite no hay LDAPS.
- Los tickets de servicio de Kerberos vuelven cifrados con **AES**, no con RC4.
  hashcat tiene un modo para cada tipo de ticket: mira el prefijo del hash antes de
  elegirlo.

Dos cosas más, vistas al jugar el lab entero desde una Kali recién instalada:

- Los paquetes de Kali llaman a dos herramientas en minúsculas, `bloodyad` y
  `certipy-ad`. Instaladas con `pip` son `bloodyAD` y `certipy`.
- proxychains trae `proxy_dns` activado. Por un túnel SOCKS eso hace que una
  herramienta que busca el KDC de Kerberos por el nombre del dominio reciba una
  dirección inventada (`Connection error (<DOMINIO>:88)`). Dale a la herramienta la
  dirección del controlador de dominio (`-dc-ip` en Impacket), o comenta `proxy_dns`
  en `/etc/proxychains4.conf` y deja los nombres que necesites en `/etc/hosts`. Con
  una de las dos basta.

**Organizadores:** las flags de este despliegue están en `soluciones/flags.txt` y
sus contraseñas en `.vagrant/ptl/` (ambos fuera de git). No compartas nunca
ninguno de los dos con los jugadores.

- Todas las contraseñas del dominio y de los servicios son **aleatorias por lab**;
  ninguna está escrita en el repo, así que leer el código no abre el dominio.
- Al final del primer `vagrant up`, las cuentas de gestión de Windows (`vagrant` y
  `Administrator`) pasan a contraseñas aleatorias: las de dominio (en los DCs) a la
  **contraseña de gestión del lab**, en `.vagrant/ptl/mgmt-password`, y cada puesto o
  servidor miembro a **la suya propia**, en `.vagrant/ptl/mgmt-password-<vm>`. El SSH
  de Linux solo acepta claves. `vagrant ssh` y los comandos de `lab.sh` siguen
  funcionando; para entrar a mano en una VM Windows, usa el fichero de esa VM.
- Cada `provision` deja la web limpia (bases de datos nuevas). Las flags y las
  contraseñas no cambian: un lab conserva las suyas hasta `destroy`.

---

## 8. Uso diario: parar, retomar, resetear

```mermaid
flowchart LR
  I(["<b>install</b>"]) --> R["<b>Lab encendido</b><br/>snapshot: guarda el punto<br/>reset: vuelve a él"]
  R -- "stop" --> O["<b>Lab apagado</b><br/>se conserva todo"]
  O -- "start" --> R
  R -- "destroy" --> D(["<b>Lab borrado</b><br/>las imágenes bajadas<br/>se quedan"])
```

| Quiero… | Comando |
|---|---|
| Apagar el lab (se conserva todo) | `stop` |
| Volver a encenderlo | `start` |
| Guardar el estado limpio | `snapshot` |
| Volver al estado limpio | `reset` |
| Ver qué está encendido | `status` |
| Poner el lab al día con una versión nueva de este repositorio | `stop`, copia los ficheros nuevos encima de los viejos (conserva la carpeta oculta `.vagrant`: es el lab) y después `start`, `provision`, `verify` y `snapshot`. No se reconstruye nada, y las flags y las contraseñas siguen siendo las mismas |
| Partida nueva con flags nuevas | `destroy` y después `up` |
| Borrarlo todo | `destroy` (las cajas descargadas se conservan) |

---

## 9. Si algo falla

1. **Lee lo que dice el script.** `up` y `provision` explican el fallo y el
   arreglo. Para un log antiguo: `diagnose logs/<fichero>.log`.
2. **Ejecuta `check`.** Muchos fallos son del entorno y ahí salen con su arreglo.
3. **Vuelve a lanzar el mismo comando.** Todo es repetible y continúa donde se
   quedó.

Fallos conocidos y qué hacer:

| Síntoma | Causa | Arreglo |
|---|---|---|
| `E_ACCESSDENIED` al crear una VM | VM rota `<inaccessible>` en VirtualBox | `check` te dice cuál; `setup` ofrece quitarla de la lista (sin borrar ficheros) |
| `... is not yet ready for SSH`, en VMware | Durante media hora después de que una VM cambie de nombre, la utilidad de Vagrant para VMware no sabe su dirección. El lab la lee entonces por su cuenta, así que esto no debería parar una instalación | Comprueba que tu copia del lab es la última. Si lo es, espera 30 minutos, repite `up` y abre un issue con el log |
| `SSH connection was reset` | Una VM que estaba encendida ha dejado de contestar. Si solo estaba ocupada, el montaje lo reintenta solo. Si se le ha roto el disco (el disco del ordenador la tuvo medio minuto sin respuesta, por ejemplo mientras se descargaba o copiaba algo grande), no vuelve a contestar | Lanza `up` otra vez. Si se para en la misma VM: `vagrant destroy -f <vm>`, luego `up`, y mientras tanto nada de descargas ni copias grandes en ese disco |
| `Timed out while waiting for the machine to boot` | Ordenador muy lento (el margen por defecto ya es 1800 s con Hyper-V, 1200 s sin él) | Sube el margen: `PTL_BOOT_TIMEOUT=2700` y repite `up` |
| `UNREACHABLE … No route to host` en una VM Windows, o una VM Windows cuya pantalla no cambia | Con Hyper-V activo una VM Windows puede colgarse por dentro (VirtualBox sigue diciendo *running*) | El watchdog la reinicia solo durante `up`/`provision` (mira `logs\watchdog-*.log`, línea `RESET`); si lo desactivaste, ejecuta `lab watch` en una segunda ventana y luego `lab provision`. Último recurso: VirtualBox > Máquina > Reiniciar |
| `VT-x is not available` / `AMD-V is disabled` | Virtualización apagada, u otro hipervisor (KVM, VMware) en uso | Actívala en la BIOS / cierra el otro hipervisor |
| `An error occurred while downloading` | Internet | Repite `up`: la descarga continúa |
| `could not be resolved` | DNS temporal | Repite el comando |
| `Ansible failed to complete successfully` | Un paso de la configuración falló | La primera línea `fatal:` dice dónde; casi siempre basta con `provision` |
| Un paso no muestra nada durante más de 40 minutos | Una VM está **En pausa** en VirtualBox: el disco está lleno | Libera espacio, reanuda la VM (VirtualBox → Máquina → Pausar) y el paso continúa. `check` lo detecta |
| VMware: `Failed to connect the Vagrant VMware Utility service` | El servicio de Vagrant para VMware no está o está parado | `setup vmware`; si ya está instalado: `Start-Service VagrantVMware` como administrador (Linux: `sudo systemctl start vagrant-vmware-utility`) |
| VMware: `An error was encountered while generating the current list of available VMware adapters` | Vagrant pregunta a VMware por sus redes a través de un pequeño servicio de VMware que se arranca cuando hace falta, y esta vez se paró nada más arrancar. Visto una vez, en un lab sano | Lanza otra vez el mismo comando: en el lab no ha cambiado nada (`up` y `provision` lo repiten solos). Si se vuelve a parar ahí, reinicia el servicio de Vagrant para VMware como administrador (`Restart-Service VagrantVMware`; Linux: `sudo systemctl restart vagrant-vmware-utility`) |
| VMware: `check` dice que Vagrant todavía no ve tu Workstation | VMware se instaló o se actualizó después de `setup vmware` | `setup vmware` otra vez |
| La Kali no llega a `10.50.0.1` | Red mal puesta | Red interna (LAN segment en VMware) `ptl_edge` exacta, IP `10.50.0.100/24`, `gw01` encendida |
| El navegador salta de `http://10.50.0.1/` a un nombre y no lo encuentra | Normal: en esa red no hay DNS | En la Kali: `echo '10.50.0.1 <ese nombre>' \| sudo tee -a /etc/hosts`, y escribe el nombre con `http://` delante |
| El portal se queda "pensando" o no abre | El lab es **solo HTTP** (no hay 443): el navegador fuerza `https` | Entra con `http://10.50.0.1/` explícito, o en incógnito |
| El portal (`http://10.50.0.1/`) no carga pero el marcador (`:8090`) sí | WEB01 no tiene ruta de vuelta al edge (`lab verify` lo comprueba) | Se repara sola en un minuto. En un lab montado antes de que esa reparación funcionase: `lab provision`, o ahora mismo `vagrant ssh web01 -c "sudo systemctl restart ptl-lab-routes"` |
| El portal muestra otra app (p. ej. una herramienta interna antigua) | El proxy quedó con la config de un build anterior | `provision` lo recrea; a mano: `vagrant ssh web01 -c "cd /opt/purplelab/web && sudo docker compose restart proxy"` |

Variables para casos especiales (se ponen antes de `up`; en Windows
`$env:NOMBRE='valor'`):

| Variable | Para qué |
|---|---|
| `PTL_BOOT_TIMEOUT=2700` | Aún más tiempo de arranque en ordenadores muy lentos (por defecto: 1800 s con Hyper-V, 1200 s sin él) |
| `PTL_CPUS=1` | Forzar 1 vCPU por VM |
| `PTL_PROVIDER=vmware` | Elegir el hipervisor para un comando (`virtualbox` o `vmware`) |
| `PTL_PARAVIRT=none` | Desactivar la paravirtualización en las VMs Windows |
| `PTL_LINUX_BOX=gusztavvargadr` | Usar la otra imagen de Ubuntu para GW01 y WEB01 (o `bento`). El lab elige solo: `bento` hasta que Vagrant Cloud cierre el 31 de diciembre de 2026, y donde ya esté descargada |
| `PTL_PREFIX=PTL2` | Otro prefijo de nombres/redes (para tener dos copias del lab) |

Si nada de esto lo resuelve, abre un issue y adjunta el log de `logs/` y la
salida de `check`.

---

## 10. Instalación manual (sin scripts)

Lo mismo que hacen los scripts, por si quieres entenderlo o tu sistema no es
compatible:

1. Instala **VirtualBox 7.x** (virtualbox.org) y **Vagrant 2.4+**
   (developer.hashicorp.com/vagrant/install).
2. En la carpeta del lab: `vagrant up`. Eso es todo: crea las VMs, prepara GW01 como
   controlador y configura el lab.
3. Repetir la configuración: `vagrant provision gw01 --provision-with controller,lab`.

---

## 11. Para quien desarrolla el lab

**Comprobaciones sin VMs** (las mismas que el CI en `.github/workflows/`; necesitan
Python 3 y, para las de Ansible, Ansible en tu máquina):

```bash
python3 -m venv .venv && . .venv/bin/activate && pip install pyyaml jinja2 -r ansible/requirements.txt
python3 tools/validate-deploy.py .                 # YAML + plantillas + matriz de flags
python3 tools/tests/test-collections.py            # cada módulo y opción existe en el Ansible fijado
ruby tools/tests/test-vmware-lease.rb              # VMware: una VM se sigue encontrando tras cambiar de nombre
bash tools/tests/test-boxes-first.sh               # las imágenes de todas las VMs se bajan antes de crear la primera (necesita Vagrant; no crea VMs)
bash tools/tests/test-host-ports.sh                # VirtualBox: ningún puerto del lab escucha fuera de 127.0.0.1 (necesita Vagrant; no crea VMs)
for p in ansible/deploy/site.yml ansible/deploy/deploy.yml \
         ansible/vulns/vulns.yml packer/provision-web01.yml; do
  ansible-playbook --syntax-check "$p" || echo "FAIL $p"
done
cd packer && packer fmt -check -diff . && packer init . && packer validate . && cd ..   # opcional
```

**Cómo está montado:**

- El `Vagrantfile` define las máquinas, crea las redes internas, **genera el
  inventario** de Ansible (`ansible/deploy/inventory/vagrant.yml`) y convierte a
  GW01 en controlador (`tools/controller-setup.sh` + provisioner `ansible_local`).
- La carpeta del repo **solo se comparte con GW01** (`/vagrant`); el resto de VMs no
  la ven, porque contiene las flags y las contraseñas.
- Las variables del lab están en `ansible/deploy/inventory/group_vars` y
  `host_vars`, junto al inventario, para que las lean todos los playbooks.

| Quieres cambiar… | Mira en |
|---|---|
| Qué VMs hay, RAM/CPU, redes | `Vagrantfile` |
| El orden de las capas | `ansible/deploy/site.yml` |
| Dominio, usuarios, grupos, uniones | `ansible/dominio.yml`, `ad-estructura.yml`, `unir-dominio.yml`, `ansible/vars/` |
| Variables del despliegue | `ansible/deploy/inventory/group_vars`, `host_vars` |
| Una vulnerabilidad (un rol por escenario) | `ansible/vulns/roles/` |
| Contenedores web | `web/` + `ansible/deploy/roles/web01_deploy` |
| Scoreboard | `scoreboard/` + `ansible/deploy/roles/gw01_scoreboard` |
| Firewall | `ansible/deploy/roles/gw01_firewall` |
| Scripts de instalación y uso | `lab.sh`, `lab.ps1`, `tools/` |

**Bucle rápido sobre un lab encendido** (los cambios en la carpeta se ven al
instante dentro de GW01):

```bash
./lab.sh provision                         # todo (idempotente)
vagrant ssh gw01                           # entrar al controlador y lanzar a mano:
cd /vagrant
ansible-playbook -i ansible/deploy/inventory/vagrant.yml ansible/deploy/site.yml --limit web01
exit
./lab.sh verify
```

> Las flags se generan una vez por lab y se guardan en `.vagrant/ptl/flags.json`, así
> que se puede volver a aplicar una sola play y la web, el dominio y el scoreboard
> siguen cuadrando. Solo `destroy` da un juego nuevo.

Antes de un pull request: las comprobaciones estáticas y, si tocaste roles,
`destroy` + `up` + `verify` con todo en verde.

---

## 12. Preguntas frecuentes

**¿Necesito WSL, Python o Ansible en Windows?** No. Solo VirtualBox y Vagrant.

**¿Funciona desde WSL?** No: usa `.\lab.cmd` desde PowerShell. WSL es un Linux
dentro de Windows y no puede ejecutar las VMs de VirtualBox por sí mismo; si lanzas
`./lab.sh` dentro de WSL, te lo dice y te manda a `lab.cmd`. Tener WSL instalado no
molesta (solo hace que VirtualBox vaya algo más lento, ver sección 4).

**¿Puedo usar VMware en vez de VirtualBox?** Sí, en Windows y Linux: ver
[Usar VMware](#usar-vmware-en-vez-de-virtualbox).

**¿Por qué va lento en mi Windows?** Probablemente Hyper-V está activo (WSL2,
Docker Desktop…). `check` lo detecta y el lab se adapta, pero va más lento. Ver la
nota de la sección 4.

**¿Y las licencias de Windows?** Las cajas usan las versiones de evaluación de
Microsoft, válidas para formación y pruebas. Caducan pasado un tiempo; `destroy` +
`up` te da unas nuevas.

**¿Cuánto disco ocupa?** Medido en una ejecución real: ~22 GB de cajas
descargadas, ~33 GB de imágenes base que VirtualBox crea a partir de ellas (una
vez; cada VM es un clon ligero de ellas), ~25 GB de VMs ya configuradas y unos pocos GB
por snapshot. En VMware, también medido: ~35 GB de imágenes y ~42 GB de VMs mientras
están encendidas (17 GB son los ficheros donde VMware guarda la memoria de cada VM, y
desaparecen al apagar el lab). Si el disco se llena, VirtualBox **pausa** las VMs (no
se pierde nada): libera espacio y pueden seguir. `destroy` lo devuelve todo menos
las cajas.

**¿Toca mi red de casa?** No. Las redes del lab son redes internas de VirtualBox
(LAN segments en VMware).
Cada VM tiene además un adaptador NAT que usa para descargar paquetes. En VirtualBox,
los únicos puertos que se abren en tu ordenador están en `127.0.0.1`, donde no llega
ninguna otra máquina: el scoreboard (8090) y los que usa Vagrant para manejar las VMs.
En VMware no se abre ninguno: tu ordenador llega a las VMs por la red NAT del propio
VMware.

**¿Qué cambia `setup` en mi ordenador?** Instala VirtualBox y Vagrant. Nada más.
`setup vmware` instala Vagrant, su servicio para VMware y su plugin, y con Workstation
26H1 o posterior copia unos pocos ajustes de VMware en el registro para que Vagrant lo
encuentre.

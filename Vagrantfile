# -*- mode: ruby -*-
# Tenant 0 — laboratorio de pentesting web + Active Directory (Vagrant + Ansible).
#
# En el ordenador solo hacen falta un hipervisor (VirtualBox o VMware Workstation) y
# Vagrant. Ansible NO se instala en el host: GW01 (que ya está en todas las redes) se
# convierte en el controlador y configura todo el lab desde dentro (ansible_local).
#
#   vagrant up                    # todo el lab (perfil lite)
#   ./lab.sh up  |  .\lab.ps1 up  # lo mismo, con comprobaciones y diagnóstico
#
# Variables opcionales (casi nunca hacen falta: se autoajustan):
#   PTL_PROVIDER=virtualbox | vmware   # hipervisor (por defecto virtualbox; ver ptl_provider)
#   PROFILE=lite | extended       # lite: WEB01, DC01, WS01, FS01, GW01; extended añade DC02, WS02, MSSQL01 y BKP01
#   PTL_CPUS=n                    # vCPU por VM (con Hyper-V activo: 1 por defecto)
#   PTL_BOOT_TIMEOUT=s            # espera de arranque (Hyper-V: 1800 s, si no 1200 s; súbelo en PCs muy lentos)
#   PTL_PARAVIRT=none|default     # paravirtualización de las VMs Windows (Hyper-V: none)
#   PTL_PREFIX=PTL                # prefijo de nombres de VM y redes (varios labs a la vez)
#
# El reto es vulnerable por diseño: NO hay interruptores por vulnerabilidad.
# El perfil solo cambia recursos y qué máquinas/módulos extra se levantan.

require "yaml"
require "digest"

# El perfil grande se pide como "extended"; por dentro (inventario, roles) se llama
# "ampliado", y ese nombre sigue valiendo.
PROFILE = ENV.fetch("PROFILE", "lite").sub(/\Aextended\z/, "ampliado")
PREFIX  = ENV.fetch("PTL_PREFIX", "PTL")
NETPFX  = PREFIX.downcase

# --- Hipervisor: VirtualBox (por defecto) o VMware Workstation ------------------
# El mismo lab con los dos. Se elige una vez y se recuerda, por este orden:
#   1. PTL_PROVIDER=virtualbox|vmware (o `vagrant up --provider ...`)
#   2. el de las VMs que ya existen en esta carpeta (start/stop/verify nunca cambian)
#   3. la elección guardada por `lab setup|install|up vmware` en .vagrant/ptl/provider
#   4. virtualbox
# Las VMs de un lab no se pueden mezclar: si ya existen con un hipervisor y se pide el
# otro, se para aquí con un mensaje claro.
PTL_PROVIDERS = { "virtualbox" => "virtualbox", "vbox" => "virtualbox",
                  "vmware" => "vmware_desktop", "vmware_desktop" => "vmware_desktop",
                  "vmware_workstation" => "vmware_desktop" }
def ptl_provider
  cli    = ARGV.join(" ")[/--provider[= ](\S+)/, 1]
  asked  = [cli, ENV["PTL_PROVIDER"]].map { |v| v.to_s.strip.downcase }.find { |v| !v.empty? }
  if asked && !PTL_PROVIDERS.key?(asked)
    raise Vagrant::Errors::VagrantError.new, "PTL_PROVIDER=#{asked} is not valid: use virtualbox or vmware."
  end
  asked  = PTL_PROVIDERS[asked] if asked
  in_use = Dir.glob(".vagrant/machines/*/{virtualbox,vmware_desktop}/id", base: __dir__)
              .map { |f| File.basename(File.dirname(f)) }.uniq
  if asked && !in_use.empty? && !in_use.include?(asked)
    raise Vagrant::Errors::VagrantError.new,
          "This folder already holds a lab made with #{in_use.first}. Delete it first (lab destroy) " \
          "or use another copy of the folder for #{asked}."
  end
  saved_file = File.join(__dir__, ".vagrant", "ptl", "provider")
  saved = File.exist?(saved_file) ? PTL_PROVIDERS[File.read(saved_file).strip.downcase] : nil
  asked || in_use.first || saved || "virtualbox"
end
PROVIDER = ptl_provider
VMWARE   = PROVIDER == "vmware_desktop"
ENV["VAGRANT_DEFAULT_PROVIDER"] = PROVIDER

# En VMware, Vagrant pregunta a su utilidad por la dirección de cada VM, y la utilidad se
# queda sin respuesta durante media hora cada vez que una VM cambia de nombre (las Linux,
# en su primer arranque). tools/ptl-vmware-lease.rb da entonces la respuesta.
if VMWARE
  require_relative "tools/ptl-vmware-lease"
  PtlVmwareLease.install!
end

# Redes internas en VMware. Los `private_network` de Vagrant crearían aquí redes
# host-only: el PC (y cualquier VM suya) tendría una pata en cada zona, y su adaptador
# ocuparía la .1, que es la de GW01. Por eso se usan LAN segments, el equivalente a la
# "red interna" de VirtualBox: solo existen entre las VMs que comparten el mismo ID.
# El ID sale del nombre de la red (ptl_edge...), así que es estable y distinto por prefijo.
def ptl_vmware_segment(net)
  b = ["52"] + Digest::SHA256.hexdigest("tenant0/#{NETPFX}_#{net}").scan(/../).first(15)
  "#{b[0, 8].join(' ')}-#{b[8, 8].join(' ')}"
end

# MAC fija por tarjeta, en el rango de VMware para MACs estáticas (00:50:56:00-3F).
# Los scripts que ponen la IP del lab reconocen la tarjeta por ella, no por su nombre.
def ptl_vmware_mac(vm, net)
  h = Digest::SHA256.digest("tenant0/#{NETPFX}/#{vm}/#{net}").bytes
  format("00:50:56:%02x:%02x:%02x", h[0] & 0x3f, h[1], h[2])
end

# Cajas base (las de Windows son versiones de evaluación de Microsoft).
#
# Ubuntu (gw01 y web01): bento solo publica en Vagrant Cloud, que CIERRA el 31-dic-2026.
# Se sigue usando mientras se pueda, porque es con la que más se ha probado el lab: hasta ese
# día, y después donde ya esté descargada (en ese PC Vagrant no necesita el registro). En los
# demás casos se usa la de gusztavvargadr: el mismo Ubuntu 24.04, en el registro del que ya
# salen las de Windows. Para elegirla a mano: PTL_LINUX_BOX=bento o PTL_LINUX_BOX=gusztavvargadr
BENTO     = "bento/ubuntu-24.04"
BENTO_MIN = "202510.26.0"
BENTO_END = Time.utc(2026, 12, 31)
# ¿Está ya descargada una versión de la caja que valga (p. ej. ">= 2601.0.0, != 2607.0.0")?
def ptl_box_downloaded?(box, versions)
  provider = ENV["VAGRANT_DEFAULT_PROVIDER"] || "virtualbox"
  boxes = File.join(ENV["VAGRANT_HOME"] || File.join(Dir.home, ".vagrant.d"), "boxes")
  wanted = Gem::Requirement.new(*versions.to_s.split(",").map(&:strip))
  # boxes/bento-VAGRANTSLASH-ubuntu-24.04/<versión>[/<arquitectura>]/<proveedor>/metadata.json
  Dir.glob("#{box.sub('/', '-VAGRANTSLASH-')}/*/{,*/}#{provider}/metadata.json", base: boxes).any? do |f|
    version = f.split("/")[1]
    Gem::Version.correct?(version) && wanted.satisfied_by?(Gem::Version.new(version))
  end
end
BOX_LINUX = case ENV["PTL_LINUX_BOX"].to_s
            when "bento" then BENTO
            when "gusztavvargadr" then "gusztavvargadr/ubuntu-server"
            else Time.now < BENTO_END || ptl_box_downloaded?(BENTO, ">= #{BENTO_MIN}") ? BENTO : "gusztavvargadr/ubuntu-server"
            end
BOX_WINSRV = "gusztavvargadr/windows-server"
BOX_WIN10  = "gusztavvargadr/windows-10"

# Registro de las cajas de gusztavvargadr (las de Windows): EL NUEVO del autor.
# El registro viejo (Vagrant Cloud / vagrantcloud.com) para estas cajas CIERRA el
# 31-dic-2026 y ya ahora sirve descargas rotas (windows-server 2607 para VirtualBox
# da 404). Apuntamos box_url al registro nuevo del autor, cuyo metadata tiene el
# formato que Vagrant espera (name/versions/providers[].url) y cuyas .box descargan
# bien.
BOX_URL = {
  "gusztavvargadr/ubuntu-server" => "https://registry.vagrant.gusztavvargadr.me/api/v2/vagrant/gusztavvargadr/ubuntu-server",
  BOX_WINSRV => "https://registry.vagrant.gusztavvargadr.me/api/v2/vagrant/gusztavvargadr/windows-server",
  BOX_WIN10  => "https://registry.vagrant.gusztavvargadr.me/api/v2/vagrant/gusztavvargadr/windows-10",
}

# Versiones de las cajas: pedimos "la más nueva que funcione" (mínimo la probada y
# saltando las que sabemos rotas). Para ignorar estas reglas: PTL_BOX_LATEST=1
BOX_VERSIONS = {
  BENTO      => ">= #{BENTO_MIN}",
  "gusztavvargadr/ubuntu-server" => ">= 2611.0.0",
  BOX_WINSRV => ">= 2601.0.0, != 2607.0.0",
  BOX_WIN10  => ">= 2511.0.0",
}

# --- Hyper-V ------------------------------------------------------------------
# Si en Windows está activo el hipervisor de Microsoft (WSL2, Docker Desktop,
# Hyper-V, VBS...), VirtualBox funciona en modo compatibilidad: más lento y
# sensible a varias vCPU y a la paravirtualización de Windows. Lo detectamos y
# ajustamos los valores por defecto; las variables PTL_* siguen mandando.
def ptl_hyperv_active?
  return ENV["PTL_HYPERV"] == "1" if ENV.key?("PTL_HYPERV")
  active = false
  if Vagrant::Util::Platform.windows? || Vagrant::Util::Platform.wsl?
    out = `powershell.exe -NoProfile -NonInteractive -Command "(Get-CimInstance Win32_ComputerSystem).HypervisorPresent" 2>&1` rescue ""
    active = out.to_s.strip.downcase.end_with?("true")
  end
  ENV["PTL_HYPERV"] = active ? "1" : "0"
  active
end
HYPERV       = ptl_hyperv_active?
BOOT_TIMEOUT = Integer(ENV.fetch("PTL_BOOT_TIMEOUT", HYPERV ? "1800" : "1200"))
PARAVIRT     = ENV.fetch("PTL_PARAVIRT", HYPERV ? "none" : "")

# --- Contraseña de gestión del lab -------------------------------------------
# Las cajas traen logins públicos: vagrant/vagrant en todas (SSH con contraseña en
# las Linux de bento, WinRM en las Windows) y el Administrator de DC01 arranca como
# "vagrant". Las redes internas se enrutan libres (es un reto de pivoting), así que
# desde el pivote esos logins darían GW01 (todas las flags), root en WEB01 o el
# dominio entero. El despliegue termina (rol mgmt_hardening) dejando las Linux solo
# con clave SSH y rotando las cuentas de gestión de Windows a esta contraseña
# ALEATORIA por lab, con un marcador por VM. Desde entonces el propio canal WinRM de
# Vagrant usa la nueva. Queda en .vagrant/ptl/mgmt-password (fuera del repo:
# .vagrant/ está en .gitignore); solo GW01 (controlador) ve esa carpeta.
# Esa contraseña es la de las cuentas de DOMINIO (CORP\Administrator, CORP\vagrant).
# Cada Windows MIEMBRO (ws01, fs01, ws02, mssql01, bkp01) recibe además SU PROPIA
# contraseña local (.vagrant/ptl/mgmt-password-<vm>, estilo LAPS): si fuera la misma
# que la del dominio, un volcado del SAM de WS01 daría el hash del administrador del
# dominio (pass-the-hash directo al DC) y se saltaría media cadena.
require "fileutils"
require "securerandom"
PTL_SECRET_DIR = File.join(__dir__, ".vagrant", "ptl")
# Lo escribe `lab up|provision` cuando la configuración termina (ver lab.sh / lab.ps1).
PTL_CONFIGURED = File.join(PTL_SECRET_DIR, "configured")
PTL_MGMT_FILE  = File.join(PTL_SECRET_DIR, "mgmt-password")
unless File.exist?(PTL_MGMT_FILE)
  FileUtils.mkdir_p(PTL_SECRET_DIR)
  File.write(PTL_MGMT_FILE, "Ptl-#{SecureRandom.alphanumeric(24)}-#{rand(10..99)}!\n")
end
PTL_MGMT_PASS = File.read(PTL_MGMT_FILE).strip
ptl_marker = ->(name) { File.join(PTL_SECRET_DIR, "hardened-#{name}") }
PTL_DCS = %w[dc01 dc02]
ptl_member_pass = lambda do |name|
  f = File.join(PTL_SECRET_DIR, "mgmt-password-#{name}")
  File.write(f, "Ptl-#{SecureRandom.alphanumeric(24)}-#{rand(10..99)}!\n") unless File.exist?(f)
  File.read(f).strip
end
# Contraseña de gestión de cada VM Windows: la del dominio en los DCs, la local
# propia en los miembros.
ptl_mgmt_for = ->(name) { PTL_DCS.include?(name) ? PTL_MGMT_PASS : ptl_member_pass.(name) }

# IDs de los LAN segments para `lab kali` (conecta la Kali del jugador a <prefijo>_edge).
if VMWARE
  segs = %w[edge dmz servers users storage].map { |n| "#{NETPFX}_#{n}=#{ptl_vmware_segment(n)}\n" }.join
  File.write(File.join(PTL_SECRET_DIR, "vmware-segments.txt"), segs)
end

# Redes del reto. La segmentación se mantiene en los dos perfiles (en Vagrant las
# redes no cuestan RAM, solo las VMs), para conservar el pivoting.
#   edge 10.50.0.0/24 · dmz 10.10.50.0/24 · servers 10.10.10.0/24
#   users 10.10.20.0/24 · storage 10.10.40.0/24 (solo ampliado)

LITE = [
  { name: "web01",   box: BOX_LINUX,  mem: 4096, cpus: 2, nics: { "dmz"=>"10.10.50.10" } },
  { name: "dc01",    box: BOX_WINSRV, mem: 4096, cpus: 2, nics: { "servers"=>"10.10.10.10" } },
  { name: "ws01",    box: BOX_WIN10,  mem: 4096, cpus: 2, nics: { "users"=>"10.10.20.101" } },
  # Servidor de ficheros: shares (pivote 1) y segundo salto del dominio (Kerberoast
  # dirigido). Solo sirve SMB/WinRM, así que con 3 GB le basta.
  { name: "fs01",    box: BOX_WINSRV, mem: 3072, cpus: 2, nics: { "servers"=>"10.10.10.30" } },
]

# Lo que AÑADE el perfil ampliado (más RAM).
AMPLIADO_EXTRA = [
  { name: "dc02",    box: BOX_WINSRV, mem: 4096, cpus: 2, nics: { "servers"=>"10.10.10.11" } },
  { name: "ws02",    box: BOX_WIN10,  mem: 4096, cpus: 2, nics: { "users"=>"10.10.20.102" } },
  { name: "mssql01", box: BOX_WINSRV, mem: 4096, cpus: 2, nics: { "servers"=>"10.10.10.20" } },
  { name: "bkp01",   box: BOX_WINSRV, mem: 4096, cpus: 2, nics: { "storage"=>"10.10.40.20" } },
]

# GW01 va en todas las redes: router/firewall (nftables), port-forward del :80,
# scoreboard y controlador de Ansible. Se define la ÚLTIMA para que arranque cuando
# el resto ya está en marcha y lo configure todo de una vez.
GW01 = { name: "gw01", box: BOX_LINUX, mem: 2048, cpus: 1,
         nics: { "edge"=>"10.50.0.1", "dmz"=>"10.10.50.1", "servers"=>"10.10.10.1",
                 "users"=>"10.10.20.1" },
         ports: [{ guest: 8090, host: 8090, id: "scoreboard" }] }
GW01[:nics]["storage"] = "10.10.40.1" if PROFILE == "ampliado"

machines  = LITE.dup
machines += AMPLIADO_EXTRA if PROFILE == "ampliado"
machines << GW01
windows   = ->(m) { m[:box].include?("windows") }
# Genera ya la contraseña de gestión de cada Windows del perfil (las de los
# miembros también), para que existan aunque solo se cargue la config de GW01
# (p. ej. `vagrant provision gw01`) cuando Ansible las lea.
machines.select(&windows).each { |m| ptl_mgmt_for.(m[:name]) }

# --- Inventario de Ansible ----------------------------------------------------
# Generado a partir de la lista de máquinas. Va junto a group_vars/ y host_vars/
# (ansible/deploy/inventory/) para que Ansible cargue las variables del lab en
# TODOS los playbooks, también los importados desde ansible/ y ansible/vulns/.
# GW01 se gestiona a sí mismo (conexión local); al resto llega por la red del lab.
names = machines.map { |m| m[:name] }
inv_hosts = {}
machines.each do |m|
  ip = m[:nics].values.first
  inv_hosts[m[:name]] =
    if m[:name] == "gw01"
      { "ansible_connection" => "local", "ansible_python_interpreter" => "/usr/bin/python3" }
    elsif windows.(m)
      { "ansible_host" => ip, "ansible_port" => 5985 }
    else
      { "ansible_host" => ip, "ansible_user" => "vagrant",
        "ansible_python_interpreter" => "/usr/bin/python3",
        "ansible_ssh_private_key_file" => "/home/vagrant/.ssh/ptl/#{m[:name]}",
        "ansible_ssh_common_args" => "-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null" }
    end
end
group = ->(list) { { "hosts" => list.to_h { |n| [n, nil] } } }
inventory = { "all" => {
  "hosts" => inv_hosts,
  "children" => {
    "windows"    => group.(machines.select(&windows).map { |m| m[:name] }),
    "linux"      => group.(machines.reject(&windows).map { |m| m[:name] }),
    "dcs"        => group.(names & %w[dc01 dc02]),
    "estaciones" => group.(names & %w[ws01 ws02]),
    "servidores" => group.(names & %w[fs01 bkp01 mssql01]),
  },
} }
INV_PATH = File.join(__dir__, "ansible", "deploy", "inventory", "vagrant.yml")
inv_text = "# GENERADO por el Vagrantfile (perfil #{PROFILE}). No editar.\n" + inventory.to_yaml
File.write(INV_PATH, inv_text) unless File.exist?(INV_PATH) && File.read(INV_PATH) == inv_text

# --- Las cajas, todas antes de la primera VM ----------------------------------
# Vagrant descarga la caja de cada VM justo antes de crearla: las de Windows (unos 10 GB
# cada una, más descomprimirlas) llegarían con VMs ya encendidas. En un disco lento eso
# las deja medio minuto sin disco, y no lo aguantan (visto en VMware: una escritura de
# 42 s rompió el disco de WEB01 y reinició DC01 a media instalación). Por eso, al levantar
# el lab entero, la primera VM trae antes las cajas que falten de todas. Con nombres
# (`vagrant up web01`) no: ahí solo se trae lo pedido.
box_wanted  = ->(box) { ENV["PTL_BOX_LATEST"] == "1" ? nil : BOX_VERSIONS[box] }
boxes_first = (ARGV & names).empty? &&
              machines.any? { |m| !ptl_box_downloaded?(m[:box], box_wanted.(m[:box])) }
ptl_boxes_first = lambda do |env, first|
  missing = names.map { |n| env.machine(n.to_sym, first.provider_name) }
                 .reject(&:box).uniq { |m| m.config.vm.box }
  fetch = Vagrant::Action::Builder.new.tap { |b| b.use Vagrant::Action::Builtin::HandleBox }
  missing.each { |m| m.action_raw(:ptl_box, fetch) }
rescue Vagrant::Errors::VagrantError
  raise   # una descarga que falla: se para aquí, antes de crear ninguna VM
rescue StandardError => e
  # Cualquier otro error es de este adelanto, no del lab (p. ej. un Vagrant que cambie
  # por dentro): se avisa y se sigue como siempre, cada caja al crear su VM.
  first.ui.warn("The VM images could not be fetched first (#{e.class}: #{e.message}). " \
                "The build goes on: each image is fetched when its VM is created.")
end

# La Kali la pone EL JUGADOR y la conecta a la red interna (en VMware, LAN segment)
# "<prefijo>_edge" (ptl_edge por defecto, 10.50.0.0/24; `lab kali` lo hace solo). Solo alcanza WEB01 por el port-forward
# del :80 que publica GW01, y el scoreboard en 10.50.0.1:8090.

Vagrant.configure("2") do |config|
  # Nunca compartir la carpeta del repo con las VMs: contiene las flags
  # (soluciones/flags.txt) y las contraseñas del lab. Solo GW01 (el controlador,
  # que el jugador no puede comprometer) la monta, más abajo.
  config.vm.synced_folder ".", "/vagrant", disabled: true

  machines.each do |m|
    config.vm.define m[:name] do |node|
      node.vm.box = m[:box]
      node.vm.box_url = BOX_URL[m[:box]] if BOX_URL[m[:box]]   # todas menos bento
      node.vm.box_version = BOX_VERSIONS[m[:box]] unless ENV["PTL_BOX_LATEST"] == "1"
      if boxes_first && m.equal?(machines.first)
        node.trigger.before :up do |t|
          t.name = "Tenant 0 fetches every VM image before the first VM starts"
          t.ruby { |env, machine| ptl_boxes_first.(env, machine) }
        end
      end
      node.vm.boot_timeout = BOOT_TIMEOUT
      # El hostname de Windows lo pone Ansible (DC01 antes de la promo; WS01 al unirse).
      node.vm.hostname = m[:name] unless windows.(m)

      unless VMWARE   # en VMware las redes van en el bloque del proveedor (LAN segments)
        m[:nics].each do |net, ip|
          node.vm.network "private_network", ip: ip, virtualbox__intnet: "#{NETPFX}_#{net}"
        end
      end
      unless VMWARE   # (en VMware no se reenvía ninguno: ver el bloque del proveedor)
        (m[:ports] || []).each do |p|
          node.vm.network "forwarded_port", guest: p[:guest], host: p[:host], host_ip: "127.0.0.1",
                          id: p[:id], auto_correct: true
        end
      end

      node.vm.provider "virtualbox" do |vb, override|
        vb.name         = "#{PREFIX}-#{m[:name].upcase}"
        vb.memory       = m[:mem]
        vb.cpus         = Integer(ENV.fetch("PTL_CPUS", HYPERV ? 1 : m[:cpus]))
        vb.linked_clone = true    # clona la caja en segundos y ahorra decenas de GB
        vb.customize ["modifyvm", :id, "--paravirtprovider", PARAVIRT] if windows.(m) && !PARAVIRT.empty?
        # Las cajas de Windows traen reenviado el escritorio remoto (3389 -> 53389) sin
        # host_ip, y un reenvío así escucha en todas las IPs del PC: también en la de la red
        # de casa. El lab no lo usa (Vagrant entra por WinRM, en 127.0.0.1): fuera. Va en
        # `override` porque la caja lo añade ahí mismo. tools/tests/test-host-ports.sh.
        override.vm.network "forwarded_port", guest: 3389, host: 53389, id: "tcp53389", disabled: true if windows.(m)
      end

      if VMWARE
        node.vm.provider "vmware_desktop" do |v, override|
          cpus = Integer(ENV.fetch("PTL_CPUS", HYPERV ? 1 : m[:cpus]))
          v.gui          = false
          v.linked_clone = true
          v.memory       = m[:mem]
          v.cpus         = cpus
          v.vmx["displayname"]          = "#{PREFIX}-#{m[:name].upcase}"
          v.vmx["cpuid.corespersocket"] = cpus.to_s   # la caja puede traer 2: con 1 vCPU no arrancaría
          v.vmx["vhv.enable"]           = "FALSE"     # nada anida VMs; con Hyper-V en el host, impediría arrancar
          # La IP de gestión se lee del DHCP de la NAT (y, cuando la utilidad de Vagrant no
          # la da, tools/ptl-vmware-lease.rb). La que da VMware Tools puede ser la del lab,
          # y a esa el PC no llega (a propósito).
          v.enable_vmrun_ip_lookup = false
          v.ssh_info_public        = true
          # Ningún puerto reenviado, ni los que añaden Vagrant y las cajas: el PC llega a cada
          # VM por su IP de la NAT. En VMware un reenvío escucha en todas las IPs del PC (no
          # solo en 127.0.0.1), reinicia la NAT de todas las VMs y, desde Workstation 26H1, la
          # utilidad de Vagrant lo escribiría donde VMware ya no mira (tools/ptl-vmware.ps1).
          # Va en `override` porque el del escritorio remoto lo añade la caja ahí mismo.
          { "ssh" => 22, "winrm" => 5985, "winrm-ssl" => 5986, "tcp53389" => 3389 }.each do |id, port|
            override.vm.network "forwarded_port", guest: port, host: 50000 + port, id: id, disabled: true
          end
          v.allowlist_verified     = true
          m[:nics].keys.each_with_index do |net, i|
            eth = "ethernet#{i + 1}"                  # ethernet0 = NAT de Vagrant
            v.vmx["#{eth}.present"]        = "TRUE"
            v.vmx["#{eth}.startconnected"] = "TRUE"
            v.vmx["#{eth}.virtualdev"]     = "e1000e"
            v.vmx["#{eth}.connectiontype"] = "pvn"
            v.vmx["#{eth}.pvnid"]          = ptl_vmware_segment(net)
            v.vmx["#{eth}.addresstype"]    = "static"
            v.vmx["#{eth}.address"]        = ptl_vmware_mac(m[:name], net)
            # Último bus PCI (pciBridge7, una función por tarjeta). Sin esto, la 4ª/5ª de
            # GW01 se enumeraría antes que la NAT, Linux la llamaría eth0 y Vagrant
            # perdería la VM (la caja solo pide DHCP en eth0).
            v.vmx["#{eth}.pcislotnumber"]  = (256 + 1024 * i).to_s
          end
        end
      end

      # Asegurar la IP del lab en las VMs Windows ANTES de que Ansible (en GW01)
      # intente alcanzarlas por esa IP. Algunas versiones de caja arrancan la NIC
      # del lab en 169.254.x.x (APIPA); entonces GW01 no llega y el despliegue
      # falla nada mas empezar. Ademas, las cajas pueden resetear la NIC del lab en
      # los reinicios que provoca la union al dominio, dejando a ws01 en APIPA justo
      # despues de unirse. El script corre por el canal WinRM/NAT de Vagrant (que
      # funciona aunque falte la IP del lab), fija la IP ahora e instala una tarea al
      # arranque que la reafirma en cada reboot: se cura sola sin controlador externo.
      if windows.(m)
        # Antes de mgmt_hardening la caja acepta vagrant/vagrant; después (marcador),
        # el canal WinRM de Vagrant usa la contraseña de gestión de ESA VM (dominio
        # en los DCs, local propia en los miembros). Se genera aquí para que exista
        # antes de que Ansible (en GW01) la lea.
        mgmt_pass = ptl_mgmt_for.(m[:name])
        node.winrm.password = File.exist?(ptl_marker.(m[:name])) ? mgmt_pass : "vagrant"
      end

      # Una VM recreada vuelve a traer vagrant/vagrant: borra su marcador. Y el lab deja de
      # estar configurado del todo: el siguiente `lab up` repite la configuración.
      node.trigger.after :destroy do |t|
        t.ruby do |_env, _machine|
          [ptl_marker.(m[:name]), PTL_CONFIGURED].each { |f| File.delete(f) if File.exist?(f) }
        end
      end

      if windows.(m)
        labip = m[:nics].values.first
        winargs = ["-LabIp", labip]
        winargs += ["-LabMac", ptl_vmware_mac(m[:name], m[:nics].keys.first), "-IsolateNat"] if VMWARE
        node.vm.provision "lab-ip", type: "shell", privileged: false,
          path: "tools/ptl-win-ip.ps1", args: winargs
      elsif VMWARE
        # En VirtualBox la IP de las Linux la pone Vagrant (private_network). WEB01 además
        # se aísla del resto de VMs por la NAT; GW01 no, porque es quien lo comprueba.
        netargs  = m[:nics].map { |net, ip| "#{ptl_vmware_mac(m[:name], net)}=#{ip}/24" }
        netargs << "--isolate-nat" unless m[:name] == "gw01"
        node.vm.provision "lab-ip", type: "shell", path: "tools/ptl-linux-net.sh", args: netargs
      end

      next unless m[:name] == "gw01"

      # --- GW01 = controlador de Ansible ------------------------------------------
      # (dmode/fmode son de VirtualBox; vmhgfs-fuse, el de VMware, usa umask.)
      node.vm.synced_folder ".", "/vagrant",
        mount_options: VMWARE ? ["umask=022"] : ["dmode=755", "fmode=644"]

      # 1) Ansible + colecciones + claves SSH del resto de VMs, dentro de GW01.
      node.vm.provision "controller", type: "shell", path: "tools/controller-setup.sh"

      # 2) Configurar todo el lab (rutas, firewall, dominio, contenedores, vulns).
      node.vm.provision "lab", type: "ansible_local" do |a|
        a.install           = false
        a.compatibility_mode = "2.0"   # ansible-core 2.20 in a venv: skip version sniffing
        a.provisioning_path = "/vagrant"
        a.config_file       = "ansible.cfg"
        a.inventory_path    = "ansible/deploy/inventory/vagrant.yml"
        a.playbook          = "ansible/deploy/site.yml"
        a.limit             = "all"
        a.extra_vars        = { "profile" => PROFILE }
      end
    end
  end
end

# Configuraciones del Sistema

<p align="center">
  <a href="https://github.com/anthonyportugal/dotfiles/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/anthonyportugal/dotfiles/ci.yml?branch=main&style=flat-square&logo=githubactions&logoColor=white&label=CI" alt="CI"></a>
  <a href="https://kernel.org"><img src="https://img.shields.io/badge/OS-Linux-FCC624?style=flat-square&logo=linux&logoColor=black" alt="Linux"></a>
  <a href="https://archlinux.org"><img src="https://img.shields.io/badge/Arch_Linux-1793D1?style=flat-square&logo=archlinux&logoColor=white" alt="Arch Linux"></a>
  <a href="https://cachyos.org"><img src="https://img.shields.io/badge/CachyOS-Supported-00A86B?style=flat-square" alt="CachyOS"></a>
  <a href="https://codeberg.org/fairyglade/ly"><img src="https://img.shields.io/badge/DM-Ly_1.4+-ff69b4?style=flat-square" alt="Ly"></a>
  <a href="https://limine-bootloader.org/"><img src="https://img.shields.io/badge/Bootloader-Limine-blue?style=flat-square" alt="Limine"></a>
  <a href="../../themes/README.md"><img src="https://img.shields.io/badge/Themes-Catppuccin_%7C_Sanctuary-cba6f7?style=flat-square" alt="Temas"></a>
  <a href="../../LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg?style=flat-square" alt="License"></a>
</p>

*Leer esto en otros idiomas:* [English](README.md)

Configuraciones modulares, reproducibles y no destructivas a nivel de sistema para **Arch Linux**. Administra la personalización del display manager ([Ly](https://codeberg.org/fairyglade/ly)) y del gestor de arranque ([Limine](https://limine-bootloader.org/)) renderizando directamente desde `themes/palettes/` (**Catppuccin Mocha** y **Sanctuary**), con respaldos automáticos solo cuando hay cambios y scripts de despliegue idempotentes.

---

## ✨ Características Principales

- 🛡️ **Personalización no destructiva del Bootloader:** Inyección pura de paleta en `limine.conf`. Parámetros del kernel, rutas initramfs, tiempos de espera y UUIDs de partición se mantienen 100% intactos.
- 📦 **Respaldos Automáticos (solo si hay cambios):** Genera copias de seguridad con fecha y hora (`.bak_YYYYMMDD_HHMMSS`) únicamente cuando `/etc/ly/*` o `/boot/limine.conf` cambian realmente, evitando acumular duplicados.
- 🔁 **Idempotencia Estricta:** Ejecutar los scripts múltiples veces nunca duplica líneas ni contamina archivos de configuración, y migra limpiamente bloques heredados `# === CATPPUCCIN THEME START ===`.
- ⚡ **Instalación Asistida de Paquetes:** Detección automática del gestor de paquetes según la jerarquía del ecosistema (`shelly` → `paru` → `yay` → `pacman`), ofreciendo instalar paquetes ausentes.
- 🧪 **Pruebas Automatizadas y CI:** Verificación completa mediante GitHub Actions y suite de pruebas no privilegiada que cubre sintaxis, ShellCheck, sintaxis Lua, validación de paletas e idempotencia de Ly y Limine.
- 🔍 **Simulación y Auditoría:** Modo de prueba (`--dry-run`) y diagnóstico del sistema (`--check`) para verificar rutas sin realizar cambios, informando claramente cuando `/boot` no es accesible sin `sudo`.
- 🕒 **Ly Display Manager Minimalista:** Pantalla de inicio TUI limpia con reloj digital central (`bigclock = en`), reloj superior en tiempo real (`%a %d %b %H:%M`), sin animaciones pesadas y en modo de 8 colores para Linux VT (`full_color = false` con índices `TB_*`) para que la paleta cargada por `startup.sh` se aplique correctamente en `TERM=linux`.
- 🎨 **Renderizado Dinámico de Paletas:** Tanto Ly como Limine se renderizan desde `themes/palettes/<id>.conf` (Catppuccin Mocha y las 36 paletas Sanctuary, además de los alias `mauve`, `pink` y `blue`). Si se omite `-t`, `dotfiles system setup` reenvía tu tema activo de `dotfiles-theme` antes de escalar con `sudo`.
- 🔒 **DNS Cifrado sobre TLS (DoT):** Resolución DNS cifrada nativa para todo el sistema mediante systemd-resolved y Quad9 (9.9.9.9) con respaldo en Cloudflare y sin daemons pesados.

---

## 🧱 Estructura del Repositorio

```text
layers/system/
├── install.sh                  # Instalador maestro unificado (flags CLI + menú interactivo)
├── palette.sh                  # Lector estricto schema-2 de paletas (themes/palettes/)
├── README.md                   # Documentación en Inglés
├── README.es.md                # Documentación en Español
├── dns/
│   ├── providers/              # Perfiles preconfigurados de proveedores DoT
│   │   ├── adguard.conf        # AdGuard DNS (bloqueo de publicidad y rastreadores)
│   │   ├── cloudflare.conf     # Cloudflare 1.1.1.1 (ultrarrápido, propósito general)
│   │   ├── cloudflare-security.conf # Cloudflare 1.1.1.2 (bloqueo de malware y phishing)
│   │   ├── mullvad.conf        # Mullvad DNS (sin registros, privacidad)
│   │   └── quad9.conf          # Quad9 9.9.9.9 (predeterminado, bloqueo de malware y amenazas)
│   └── setup.sh                # Instalador modular para /etc/systemd/resolved.conf.d/
├── ly/
│   ├── config.ini              # Configuración 8 colores VT (INI para Ly <= 1.4)
│   ├── config.lua              # Configuración 8 colores VT (Lua para Ly >= 1.5+)
│   ├── startup.sh              # Plantilla de paleta de 16 colores para TTY
│   └── setup.sh                # Instalador/renderizador modular para /etc/ly/
├── limine/
│   └── setup.sh                # Inyector dinámico y no destructivo de paleta para limine.conf
└── tests/
    └── test_suite.sh           # Suite automatizada de pruebas aisladas (sin root)
```

---

## 🚀 Instalación y Uso

### 1. Clonar Repositorio

```bash
git clone https://github.com/anthonyportugal/dotfiles.git ~/.dotfiles
cd ~/.dotfiles/layers/system
```

### 2. Auditoría del Estado del Sistema (Modo Seguro)

Antes de aplicar cualquier cambio, puedes verificar qué componentes están instalados y dónde se encuentran las configuraciones activas:

```bash
./install.sh --check
```

### 3. Modo Simulación (Dry-Run)

Simula la instalación para previsualizar exactamente qué acciones y rutas se utilizarían sin alterar el disco:

```bash
sudo ./install.sh --dry-run
```

### 4. Despliegue de Configuraciones

#### Opción A: `dotfiles system` (Recomendado)

El CLI del monorepo es el punto de entrada de esta capa. Solo escala con `sudo` para el instalador, instala el paquete `ly` con el backend de paquetes compartido y guarda la selección aplicada en `~/.local/state/dotfiles/system.receipt`. `bootstrap`, `sync` y `update` nunca la ejecutan.

```bash
# Menú interactivo de selección
dotfiles system setup --lang es

# Instalación desatendida de todos los componentes, instalando ly si falta
dotfiles system setup --all --install

# Seleccionar cualquier paleta de themes/palettes/ (o alias: mauve, pink, blue)
dotfiles system setup --all --theme sanctuary-compline-amber

# Flags componibles: instalar solo Ly y DNS (sin tocar Limine); usa el tema activo si se omite -t
dotfiles system setup --ly --dns --provider quad9

# Auditar sin sudo, con la selección guardada
dotfiles system doctor
```

`sudo ./install.sh` con los mismos flags de componentes sigue funcionando para una ejecución puntual, pero no instala paquetes ni guarda la selección.

#### Opción B: Instalación Modular

Puedes instalar o actualizar componentes de manera individual:

* **Solo DNS-over-TLS (DoT):**
  ```bash
  # Desplegar proveedor predeterminado (Quad9 9.9.9.9)
  sudo ./dns/setup.sh

  # O seleccionar un perfil preconfigurado: quad9, cloudflare, cloudflare-security, adguard, mullvad
  sudo ./dns/setup.sh --provider adguard

  # O especificar endpoints DoT personalizados (ej. NextDNS)
  sudo ./dns/setup.sh --custom "45.90.28.0#mi-id.dns.nextdns.io"
  ```

* **Solo Ly Display Manager:**
  ```bash
  # Desplegar temas (los archivos sin cambios no se tocan ni generan respaldos)
  sudo ./ly/setup.sh

  # O especificar cualquier paleta (o alias: mauve, pink, blue)
  sudo ./ly/setup.sh --theme sanctuary-compline-amber
  ```
  *Para habilitar Ly como display manager predeterminado en el arranque:*
  ```bash
  sudo systemctl enable ly@tty1.service
  ```

* **Solo Limine Bootloader:**
  ```bash
  # Instala el tema predeterminado (catppuccin-mocha-mauve)
  sudo ./limine/setup.sh

  # O especifica cualquier paleta (o alias: mauve, pink, blue)
  sudo ./limine/setup.sh --theme sanctuary-compline-amber

  # Si tu archivo limine.conf está en una ruta personalizada
  sudo ./limine/setup.sh --config /ruta/a/limine.conf
  ```

> [!NOTE]
> **Secure Boot en CachyOS:**  
> Si tienes Secure Boot activado en Limine 11.2+, añade la bandera `--enroll` para actualizar el checksum BLAKE2B automáticamente:
> ```bash
> sudo ./limine/setup.sh --enroll
> ```

---

## 🧪 Pruebas Automatizadas

El repositorio incluye una suite completa de pruebas no destructivas que se ejecuta en un entorno aislado y sin privilegios de root:

```bash
./tests/smoke.sh
```

Las pruebas validan:
1. **Sintaxis de Scripts de Shell:** Validación estática (`bash -n`) para todos los scripts.
2. **Sintaxis de Bytecode Lua:** Compilación y verificación sintáctica de `ly/config.lua`.
3. **Tokens y Paleta de Ly:** Confirma `start_cmd`, `bigclock = en`, índices de 8 colores VT, `restart_cmd` válido, renderizado dinámico Sanctuary y ausencia de respaldos innecesarios.
4. **Resolución de Paletas:** Valida que `palette.sh` resuelva alias heredados (`mauve`, `pink`, `blue`) y paletas Sanctuary desde `themes/palettes/`.
5. **Idempotencia y Seguridad del Bootloader:** Simulación de varias pasadas asegurando que entradas del kernel, initramfs y UUIDs nunca se dupliquen o corrompan, migración de bloques heredados de Catppuccin, ausencia de respaldos cuando no hay cambios y aviso claro cuando `/boot` no es accesible sin `sudo`.
6. **Diagnósticos CLI y Dry-Run:** Verifica que las banderas `--check`, `--dry-run` y `--help` operen limpiamente.

---

## 🔄 Restauración y Recuperación

Dado que cada ejecución crea un respaldo con fecha y hora antes de tocar cualquier archivo, restaurar un estado previo es muy sencillo:

### Restaurar Configuración de Ly
```bash
# Listar respaldos disponibles
ls -la /etc/ly/config.ini.bak_*

# Restaurar el respaldo deseado
sudo cp /etc/ly/config.ini.bak_<TIMESTAMP> /etc/ly/config.ini
```

### Restaurar Configuración de Limine
```bash
# Listar respaldos disponibles
ls -la /boot/limine*.bak_* /boot/limine/*.bak_* 2>/dev/null

# Restaurar el respaldo deseado
sudo cp /boot/limine.conf.bak_<TIMESTAMP> /boot/limine.conf
```

---

## 👤 Autor

Diseñado y mantenido por [Anthony Portugal](https://anthonyportugal.github.io/es/).

---

## 📄 Licencia y Reconocimientos

- **Licencia:** Distribuido bajo la [Licencia MIT](../../LICENSE).
- **Temas:** Renderizados desde las definiciones unificadas en `themes/palettes/` ([Catppuccin](https://github.com/catppuccin/catppuccin) y [Sanctuary](../../themes/README.md)).
- **Proyectos Upstream:**
  - [Ly Display Manager](https://codeberg.org/fairyglade/ly)
  - [Limine Bootloader](https://limine-bootloader.org/)

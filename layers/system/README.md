# System Configurations

<p align="center">
  <a href="https://github.com/anthonyportugal/dotfiles/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/anthonyportugal/dotfiles/ci.yml?branch=main&style=flat-square&logo=githubactions&logoColor=white&label=CI" alt="CI"></a>
  <a href="https://kernel.org"><img src="https://img.shields.io/badge/OS-Linux-FCC624?style=flat-square&logo=linux&logoColor=black" alt="Linux"></a>
  <a href="https://archlinux.org"><img src="https://img.shields.io/badge/Arch_Linux-1793D1?style=flat-square&logo=archlinux&logoColor=white" alt="Arch Linux"></a>
  <a href="https://cachyos.org"><img src="https://img.shields.io/badge/CachyOS-Supported-00A86B?style=flat-square" alt="CachyOS"></a>
  <a href="https://codeberg.org/fairyglade/ly"><img src="https://img.shields.io/badge/DM-Ly_1.4+-ff69b4?style=flat-square" alt="Ly"></a>
  <a href="https://limine-bootloader.org/"><img src="https://img.shields.io/badge/Bootloader-Limine-blue?style=flat-square" alt="Limine"></a>
  <a href="../../themes/README.md"><img src="https://img.shields.io/badge/Themes-Catppuccin_%7C_Sanctuary-cba6f7?style=flat-square" alt="Themes"></a>
  <a href="../../LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg?style=flat-square" alt="License"></a>
</p>

*Read this in other languages:* [Español](README.es.md)

Modular, reproducible, and non-destructive system-level configurations and theming for **Arch Linux**. Manages display manager ([Ly](https://codeberg.org/fairyglade/ly)) and bootloader ([Limine](https://limine-bootloader.org/)) styling rendered directly from the monorepo's `themes/palettes/` definitions (**Catppuccin Mocha** and **Sanctuary**), backed by automatic backups on change and idempotent deployment scripts.

---

## ✨ Key Highlights

- 🛡️ **Non-Destructive Bootloader Theming:** Pure palette injection into `limine.conf`. Kernel command lines, initramfs paths, boot timeout, and partition UUIDs remain 100% untouched.
- 📦 **Timestamped Safety Backups (on change only):** Automatically creates timestamped backups (`.bak_YYYYMMDD_HHMMSS`) only when `/etc/ly/*` or `/boot/limine.conf` actually changes, so re-running setup never piles up duplicate backups.
- 🔁 **Strict Idempotency:** Running scripts multiple times never duplicates lines or pollutes configuration blocks, and migrates legacy `# === CATPPUCCIN THEME START ===` blocks cleanly.
- ⚡ **Assisted Package Installation:** Auto-detects your system package manager following ecosystem priority (`shelly` → `paru` → `yay` → `pacman`) and offers to install missing components automatically.
- 🧪 **Automated Testing & CI:** Verified through GitHub Actions and an unprivileged test suite covering shell syntax, ShellCheck linting, Lua syntax, palette validation, and bootloader/Ly idempotency mocks.
- 🔍 **Dry-Run & System Audit:** Complete simulation mode (`--dry-run`) and diagnostic audit (`--check`) to inspect targets without making system changes, reporting an informative note when `/boot` is unreadable without `sudo`.
- 🕒 **Minimalist Ly Display Manager:** Clean TUI login screen with central digital clock (`bigclock = en`), real-time top clock (`%a %d %b %H:%M`), zero visual bloat, and 8-color Linux VT mode (`full_color = false` with `TB_*` slot indices) so the active palette programmed by `startup.sh` renders accurately on `TERM=linux`.
- 🎨 **Dynamic Palette Rendering:** Both Ly and Limine render directly from `themes/palettes/<id>.conf` (Catppuccin Mocha and all 36 Sanctuary palettes, plus legacy `mauve`, `pink`, and `blue` aliases). When `-t` is omitted, `dotfiles system setup` forwards your active `dotfiles-theme` selection before escalating with `sudo`.
- 🔒 **Encrypted DNS-over-TLS (DoT):** Native system-wide encrypted DNS via systemd-resolved and Quad9 (9.9.9.9) with Cloudflare fallback, zero background daemons.

---

## 🧱 Repository Structure

```text
layers/system/
├── install.sh                  # Unified master installer (CLI flags + interactive menu)
├── palette.sh                  # Shared schema-2 palette loader (themes/palettes/)
├── README.md                   # English documentation
├── README.es.md                # Spanish documentation
├── dns/
│   ├── providers/              # Preconfigured DoT provider profiles
│   │   ├── adguard.conf        # AdGuard DNS (ad and tracker blocking)
│   │   ├── cloudflare.conf     # Cloudflare 1.1.1.1 (ultra-fast, general purpose)
│   │   ├── cloudflare-security.conf # Cloudflare 1.1.1.2 (malware & phishing protection)
│   │   ├── mullvad.conf        # Mullvad DNS (zero-logging, privacy)
│   │   └── quad9.conf          # Quad9 9.9.9.9 (default, threat & malware blocking)
│   └── setup.sh                # Modular installer for /etc/systemd/resolved.conf.d/
├── ly/
│   ├── config.ini              # 8-color VT configuration (INI for Ly <= 1.4)
│   ├── config.lua              # 8-color VT configuration (Lua for Ly >= 1.5+)
│   ├── startup.sh              # Linux Virtual Terminal (TTY) 16-color palette template
│   └── setup.sh                # Modular installer/renderer for /etc/ly/
├── limine/
│   └── setup.sh                # Non-destructive dynamic palette injector for limine.conf
└── tests/
    └── test_suite.sh           # Standalone automated test harness (unprivileged)
```

---

## 🚀 Installation & Usage

### 1. Clone Repository

```bash
git clone https://github.com/anthonyportugal/dotfiles.git ~/.dotfiles
cd ~/.dotfiles/layers/system
```

### 2. Audit System State (Safe Check)

Before applying any changes, you can verify which components are installed and where configurations reside:

```bash
./install.sh --check
```

### 3. Dry-Run Simulation

Simulate the deployment to preview exact actions and paths without modifying the filesystem:

```bash
sudo ./install.sh --dry-run
```

### 4. Deploy Configurations

#### Option A: `dotfiles system` (Recommended)

The monorepo CLI is the entrypoint of this layer. It escalates with `sudo` only for the installer, installs the `ly` package through the shared package backend, and saves the applied selection in `~/.local/state/dotfiles/system.receipt`. `bootstrap`, `sync` and `update` never run it.

```bash
# Interactive selection menu
dotfiles system setup

# Non-interactive installation of all components, installing ly if missing
dotfiles system setup --all --install

# Select any palette from themes/palettes/ (or legacy: mauve, pink, blue)
dotfiles system setup --all --theme sanctuary-compline-amber

# Composable flags: install only Ly and DNS (skip Limine); uses active dotfiles-theme when -t is omitted
dotfiles system setup --ly --dns --provider quad9

# Audit without sudo, with the saved selection
dotfiles system doctor
```

`sudo ./install.sh` with the same component flags still works for a single run, but it neither installs packages nor saves the selection.

#### Option B: Modular Installation

You can install or update components individually:

* **DNS-over-TLS (DoT) only:**
  ```bash
  # Deploy default provider (Quad9 9.9.9.9)
  sudo ./dns/setup.sh

  # Or select a preset: quad9, cloudflare, cloudflare-security, adguard, mullvad
  sudo ./dns/setup.sh --provider adguard

  # Or specify custom DoT endpoints (e.g. NextDNS)
  sudo ./dns/setup.sh --custom "45.90.28.0#my-id.dns.nextdns.io"
  ```

* **Ly Display Manager only:**
  ```bash
  # Deploy theme files (unchanged files are left untouched without backups)
  sudo ./ly/setup.sh

  # Or specify any palette id (or legacy: mauve, pink, blue)
  sudo ./ly/setup.sh --theme sanctuary-compline-amber
  ```
  *To enable Ly as your system default display manager:*
  ```bash
  sudo systemctl enable ly@tty1.service
  ```

* **Limine Bootloader only:**
  ```bash
  # Installs default (catppuccin-mocha-mauve)
  sudo ./limine/setup.sh

  # Or specify any palette id (or legacy: mauve, pink, blue)
  sudo ./limine/setup.sh --theme sanctuary-compline-amber

  # If your config is at a custom path
  sudo ./limine/setup.sh --config /path/to/limine.conf
  ```

> [!NOTE]
> **CachyOS Secure Boot:**  
> If you have Secure Boot enabled with Limine 11.2+, pass `--enroll` to update the BLAKE2B config checksum automatically:
> ```bash
> sudo ./limine/setup.sh --enroll
> ```

---

## 🧪 Automated Testing

The repository includes a comprehensive, non-destructive test suite that runs in an isolated, unprivileged environment without modifying any system files:

```bash
./tests/smoke.sh
```

Tests include:
1. **Shell Script Syntax:** Static validation (`bash -n`) for all scripts.
2. **Lua Bytecode Syntax:** Bytecode compilation and parse validation for `ly/config.lua`.
3. **Ly Tokens & Palette:** Confirms `start_cmd`, `bigclock = en`, 8-color VT indices, valid `restart_cmd`, dynamic Sanctuary rendering, and no-op backup skipping.
4. **Palette Resolution:** Validates `palette.sh` resolves legacy aliases (`mauve`, `pink`, `blue`) and Sanctuary palettes from `themes/palettes/`.
5. **Bootloader Idempotency & Safety:** Multi-pass injection mock ensuring kernel lines, initramfs, and UUIDs are never damaged or duplicated, legacy Catppuccin blocks migrate cleanly, unchanged re-applies skip backups, and unreadable `/boot` directories report an informative message.
6. **CLI Diagnostics & Dry-Run:** Asserts that `--check`, `--dry-run`, and `--help` flags operate cleanly.

---

## 🔄 Rollback & Recovery

Because every execution creates a timestamped backup before touching target files, restoring an earlier state is straightforward:

### Restore Ly Configuration
```bash
# List available backups
ls -la /etc/ly/config.ini.bak_*

# Restore desired backup
sudo cp /etc/ly/config.ini.bak_<TIMESTAMP> /etc/ly/config.ini
```

### Restore Limine Configuration
```bash
# List available backups
ls -la /boot/limine*.bak_* /boot/limine/*.bak_* 2>/dev/null

# Restore desired backup
sudo cp /boot/limine.conf.bak_<TIMESTAMP> /boot/limine.conf
```

---

## 👤 Author

Architected and maintained by [Anthony Portugal](https://anthonyportugal.github.io).

---

## 📄 License & Acknowledgements

- **License:** Distributed under the [MIT License](../../LICENSE).
- **Themes:** Rendered from the repository's unified `themes/palettes/` definitions ([Catppuccin](https://github.com/catppuccin/catppuccin) and [Sanctuary](../../themes/README.md)).
- **Upstream Projects:**
  - [Ly Display Manager](https://codeberg.org/fairyglade/ly)
  - [Limine Bootloader](https://limine-bootloader.org/)

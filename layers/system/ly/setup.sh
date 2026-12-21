#!/usr/bin/env bash
# ==============================================================================
# Ly Display Manager - Setup & Configuration Installer
# ==============================================================================
# Safely installs a themed Ly configuration to /etc/ly/
# Renders colors from themes/palettes/<id>.conf (Catppuccin or Sanctuary).
# Supports both legacy INI (Ly <= 1.4.x) and modern Lua (Ly >= 1.5.x / master).
# Injects the active 16-color palette into Linux Virtual Terminal via startup.sh.
# Creates timestamped backups only when a target file actually changes.
# ==============================================================================

set -euo pipefail

# Visual formatting
BOLD='\033[1m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
RESET='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=SCRIPTDIR/../palette.sh
source "${SCRIPT_DIR}/../palette.sh"
SOURCE_INI="${SCRIPT_DIR}/config.ini"
SOURCE_LUA="${SCRIPT_DIR}/config.lua"
SOURCE_STARTUP="${SCRIPT_DIR}/startup.sh"
# DOTFILES_LY_TARGET_DIR only lets the test suite deploy into a scratch copy.
TARGET_DIR="${DOTFILES_LY_TARGET_DIR:-/etc/ly}"
TARGET_INI="${TARGET_DIR}/config.ini"
TARGET_LUA="${TARGET_DIR}/config.lua"
TARGET_STARTUP="${TARGET_DIR}/startup.sh"

THEME_NAME="${SYSTEM_DEFAULT_THEME}"
THEME_EXPLICIT=false
DRY_RUN=false
CHECK_ONLY=false
RENDER_DIR=""

cleanup_render() {
    if [[ -n "${RENDER_DIR}" && -d "${RENDER_DIR}" ]]; then
        rm -rf -- "${RENDER_DIR}"
    fi
}
trap cleanup_render EXIT

log_info()    { printf "${BLUE}[INFO]${RESET} %s\n" "$*"; }
log_success() { printf "${GREEN}[OK]${RESET}   %s\n" "$*"; }
log_warn()    { printf "${YELLOW}[WARN]${RESET} %s\n" "$*"; }
log_error()   { printf "${RED}[ERROR]${RESET} %s\n" "$*"; }

usage() {
    cat <<USAGE
Usage: sudo $(basename "$0") [OPTIONS]

Options:
  -t, --theme <id>  Palette id from themes/palettes/ (or legacy: mauve, pink, blue)
  -n, --dry-run     Simulate actions without writing any files
  -c, --check       Audit current Ly configuration and service state
  -h, --help        Show this help message

Description:
  Installs a themed configuration for the Ly display manager rendered from
  themes/palettes/<id>.conf (default: catppuccin-mocha-mauve).
  Deploys config.ini, config.lua, and startup.sh (Linux VT palette injection)
  to ensure full compatibility across official packages (ly-dm / Ly 1.4.1)
  and manual source builds.
  The ly package itself is installed by 'dotfiles system setup --ly --install'.
USAGE
}

# Parse command line flags
while [[ $# -gt 0 ]]; do
    case "$1" in
        -t|--theme)
            if [[ $# -lt 2 || -z "$2" ]]; then
                log_error "Missing value for $1"
                usage
                exit 1
            fi
            THEME_NAME="$2"
            THEME_EXPLICIT=true
            shift 2
            ;;
        -n|--dry-run)
            DRY_RUN=true
            shift
            ;;
        -c|--check)
            CHECK_ONLY=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            usage
            exit 1
            ;;
    esac
done

printf '%b\n' "${BOLD}================================================================${RESET}"
printf '%b\n' "${BOLD}             Ly Display Manager - Theme Installer               ${RESET}"
printf '%b\n\n' "${BOLD}================================================================${RESET}"

if ! system_load_palette "${THEME_NAME}"; then
    log_error "Could not load palette '${THEME_NAME}'."
    exit 1
fi

# Verify source configuration files exist
if [[ ! -f "${SOURCE_INI}" ]]; then
    log_error "Source INI configuration not found: ${SOURCE_INI}"
    exit 1
fi
if [[ ! -f "${SOURCE_LUA}" ]]; then
    log_error "Source Lua configuration not found: ${SOURCE_LUA}"
    exit 1
fi
if [[ ! -f "${SOURCE_STARTUP}" ]]; then
    log_error "Source startup script not found: ${SOURCE_STARTUP}"
    exit 1
fi

# Multi-path binary discovery (supports ly, ly-dm, manual installs, and package builds)
find_ly_binary() {
    local candidates=(
        "ly"
        "ly-dm"
        "/usr/bin/ly"
        "/usr/bin/ly-dm"
        "/usr/local/bin/ly"
        "/usr/local/bin/ly-dm"
        "/opt/ly/bin/ly"
        "/opt/ly/ly"
    )

    for bin in "${candidates[@]}"; do
        if [[ "${bin}" == /* ]]; then
            if [[ -f "${bin}" && -x "${bin}" ]]; then
                echo "${bin}"
                return 0
            fi
        else
            if command -v "${bin}" >/dev/null 2>&1; then
                command -v "${bin}"
                return 0
            fi
        fi
    done

    # Check running processes
    if pgrep -x "ly" >/dev/null 2>&1; then
        echo "(running process 'ly')"
        return 0
    elif pgrep -x "ly-dm" >/dev/null 2>&1; then
        echo "(running process 'ly-dm')"
        return 0
    fi

    return 1
}

# Systemd service discovery
find_ly_service() {
    if ! command -v systemctl >/dev/null 2>&1; then
        return 1
    fi

    local units=(
        "ly@tty1.service"
        "ly@tty2.service"
        "ly.service"
        "ly@.service"
        "ly-kmsconvt@.service"
    )

    for unit in "${units[@]}"; do
        if systemctl is-enabled "${unit}" >/dev/null 2>&1; then
            echo "${unit} (enabled)"
            return 0
        elif systemctl is-active "${unit}" >/dev/null 2>&1; then
            echo "${unit} (active)"
            return 0
        fi
    done

    # Check if any unit file exists
    for unit in "${units[@]}"; do
        if grep -q "${unit}" < <(systemctl list-unit-files "${unit}" 2>/dev/null); then
            echo "${unit} (available, disabled)"
            return 0
        fi
    done

    return 1
}

DETECTED_BIN="$(find_ly_binary || true)"
DETECTED_SERVICE="$(find_ly_service || true)"

render_ly_files() {
    local c0 c1 c2 c3 c4 c5 c6 c7 c8 c9 c10 c11 c12 c13 c14 c15

    c0="$(system_color_raw background upper)"
    c1="$(system_color_raw urgent upper)"
    c2="$(system_color_raw ansi_green upper)"
    c3="$(system_color_raw ansi_yellow upper)"
    c4="$(system_color_raw ansi_blue upper)"
    c5="$(system_color_raw accent upper)"
    c6="$(system_color_raw ansi_cyan upper)"
    c7="$(system_color_raw foreground upper)"
    c8="$(system_color_raw surface_strong upper)"
    c9="$(system_color_raw ansi_bright_red upper)"
    c10="$(system_color_raw ansi_bright_green upper)"
    c11="$(system_color_raw ansi_bright_yellow upper)"
    c12="$(system_color_raw ansi_bright_blue upper)"
    c13="$(system_color_raw ansi_bright_magenta upper)"
    c14="$(system_color_raw ansi_bright_cyan upper)"
    c15="$(system_color_raw ansi_bright_white upper)"

    RENDER_DIR="$(mktemp -d)"

    sed -E "s|^# Palette: .*|# Palette: ${SYSTEM_THEME_ID}|" \
        "${SOURCE_INI}" > "${RENDER_DIR}/config.ini"

    sed -E "s|^-- Palette: .*|-- Palette: ${SYSTEM_THEME_ID}|" \
        "${SOURCE_LUA}" > "${RENDER_DIR}/config.lua"

    cat <<EOF > "${RENDER_DIR}/startup.sh"
#!/bin/sh
# ==============================================================================
# Ly Display Manager - TTY Palette Setup Script
# ==============================================================================
# Executes before Ly takes control of the TTY.
# Applies the 16-color '${SYSTEM_THEME_ID}' palette to the Linux kernel console.
# ==============================================================================

if [ "\$TERM" = "linux" ]; then
    # ${SYSTEM_THEME_ID} palette (16 ANSI colors for Linux VT)
    BLACK="${c0}"        # Color 0:  Background
    DARK_RED="${c1}"     # Color 1:  Red
    DARK_GREEN="${c2}"   # Color 2:  Green
    DARK_YELLOW="${c3}"  # Color 3:  Yellow
    DARK_BLUE="${c4}"    # Color 4:  Blue
    DARK_MAGENTA="${c5}" # Color 5:  Accent / Border
    DARK_CYAN="${c6}"    # Color 6:  Cyan
    LIGHT_GRAY="${c7}"   # Color 7:  Foreground
    DARK_GRAY="${c8}"    # Color 8:  Bright Black / Surface
    RED="${c9}"          # Color 9:  Bright Red
    GREEN="${c10}"        # Color 10: Bright Green
    YELLOW="${c11}"       # Color 11: Bright Yellow
    BLUE="${c12}"         # Color 12: Bright Blue
    MAGENTA="${c13}"      # Color 13: Bright Magenta
    CYAN="${c14}"         # Color 14: Bright Cyan
    WHITE="${c15}"        # Color 15: Bright White

    COLORS="\${BLACK} \${DARK_RED} \${DARK_GREEN} \${DARK_YELLOW} \${DARK_BLUE} \${DARK_MAGENTA} \${DARK_CYAN} \${LIGHT_GRAY} \${DARK_GRAY} \${RED} \${GREEN} \${YELLOW} \${BLUE} \${MAGENTA} \${CYAN} \${WHITE}"

    i=0
    for col in \$COLORS; do
        printf "\033]P%x%s" "\$i" "\$col"
        i=\$(( i + 1 ))
    done

    # Clear screen to eliminate background artifacting with new palette
    clear
fi
EOF
}

# Check / Audit mode
if [[ "${CHECK_ONLY}" == true ]]; then
    local_bg="$(system_color_raw background lower)"
    local_bg_upper="${local_bg^^}"
    log_info "Performing configuration and service audit..."
    if [[ -n "${DETECTED_BIN}" ]]; then
        log_success "Ly binary detected: ${DETECTED_BIN}"
    else
        log_warn "Ly binary was not found in common system paths or PATH."
    fi

    if [[ -n "${DETECTED_SERVICE}" ]]; then
        log_success "Ly service state: ${DETECTED_SERVICE}"
    else
        log_info "No enabled Ly systemd service detected."
    fi

    if [[ -f "${TARGET_STARTUP}" ]]; then
        log_success "Startup script exists at ${TARGET_STARTUP}"
        if [[ "${THEME_EXPLICIT}" == true ]]; then
            if grep -qi "BLACK=\"${local_bg_upper}\"" "${TARGET_STARTUP}" 2>/dev/null; then
                log_success "TTY palette matches '${SYSTEM_THEME_ID}' in ${TARGET_STARTUP}"
            else
                log_info "TTY palette in ${TARGET_STARTUP} differs from '${SYSTEM_THEME_ID}'"
            fi
        elif grep -q 'BLACK="' "${TARGET_STARTUP}" 2>/dev/null; then
            log_info "Configured TTY background in ${TARGET_STARTUP}: $(grep -m1 '^    BLACK=' "${TARGET_STARTUP}" | sed -E 's/.*BLACK="([^"]+)".*/#\1/')"
        fi
    else
        log_warn "No startup script found in ${TARGET_DIR}"
    fi

    if [[ -f "${TARGET_INI}" ]]; then
        log_success "INI config exists at ${TARGET_INI}"
        if [[ "${THEME_EXPLICIT}" == true ]]; then
            if grep -qx "# Palette: ${SYSTEM_THEME_ID}" "${TARGET_INI}" 2>/dev/null; then
                log_success "Theme '${SYSTEM_THEME_ID}' configured in ${TARGET_INI}"
            else
                log_info "Theme in ${TARGET_INI} differs from '${SYSTEM_THEME_ID}'"
            fi
        elif grep -q '^# Palette:' "${TARGET_INI}" 2>/dev/null; then
            log_info "Configured INI palette: $(grep -m1 '^# Palette:' "${TARGET_INI}" | sed 's/^# Palette:[[:space:]]*//')"
        fi
        if grep -q '^full_color = false$' "${TARGET_INI}" 2>/dev/null; then
            log_success "8-color Linux VT mode enabled in ${TARGET_INI}"
        fi
        if grep -q "bigclock = en" "${TARGET_INI}" 2>/dev/null; then
            log_success "Central digital clock (bigclock) enabled in ${TARGET_INI}"
        fi
    fi

    if [[ -f "${TARGET_LUA}" ]]; then
        log_success "Lua config exists at ${TARGET_LUA}"
        if [[ "${THEME_EXPLICIT}" == true ]]; then
            if grep -qx -- "-- Palette: ${SYSTEM_THEME_ID}" "${TARGET_LUA}" 2>/dev/null; then
                log_success "Theme '${SYSTEM_THEME_ID}' configured in ${TARGET_LUA}"
            else
                log_info "Theme in ${TARGET_LUA} differs from '${SYSTEM_THEME_ID}'"
            fi
        elif grep -q '^-- Palette:' "${TARGET_LUA}" 2>/dev/null; then
            log_info "Configured Lua palette: $(grep -m1 '^-- Palette:' "${TARGET_LUA}" | sed 's/^-- Palette:[[:space:]]*//')"
        fi
    fi

    exit 0
fi

# Ensure root privileges
if [[ "${DRY_RUN}" == false && "$(id -u)" -ne 0 && -z "${DOTFILES_LY_TARGET_DIR:-}" ]]; then
    log_error "This script requires root privileges to modify ${TARGET_DIR}."
    printf "\nPlease run with sudo:\n  sudo %s\n\n" "$0"
    exit 1
fi

# Handle missing Ly binary: the configuration is still deployed.
if [[ -z "${DETECTED_BIN}" ]]; then
    log_warn "Ly binary was not found in system PATH."
    log_info "Install it with: dotfiles system setup --ly --install"
else
    log_success "Found Ly binary: ${DETECTED_BIN}"
fi

render_ly_files
RENDERED_INI="${RENDER_DIR}/config.ini"
RENDERED_LUA="${RENDER_DIR}/config.lua"
RENDERED_STARTUP="${RENDER_DIR}/startup.sh"

# Handle dry-run mode
if [[ "${DRY_RUN}" == true ]]; then
    log_info "[DRY-RUN] Selected theme: ${SYSTEM_THEME_ID} (${SYSTEM_PALETTE_FILE})"
    log_info "[DRY-RUN] Target directory: ${TARGET_DIR}"
    if [[ -f "${TARGET_STARTUP}" ]] && ! cmp -s "${RENDERED_STARTUP}" "${TARGET_STARTUP}"; then
        log_info "[DRY-RUN] Would create backup: ${TARGET_STARTUP}.bak_$(date +%Y%m%d_%H%M%S)"
    fi
    if [[ -f "${TARGET_INI}" ]] && ! cmp -s "${RENDERED_INI}" "${TARGET_INI}"; then
        log_info "[DRY-RUN] Would create backup: ${TARGET_INI}.bak_$(date +%Y%m%d_%H%M%S)"
    fi
    if [[ -f "${TARGET_LUA}" ]] && ! cmp -s "${RENDERED_LUA}" "${TARGET_LUA}"; then
        log_info "[DRY-RUN] Would create backup: ${TARGET_LUA}.bak_$(date +%Y%m%d_%H%M%S)"
    fi
    log_info "[DRY-RUN] Would deploy startup.sh -> ${TARGET_STARTUP} (mode 0755)"
    log_info "[DRY-RUN] Would deploy INI config -> ${TARGET_INI} (mode 0644)"
    log_info "[DRY-RUN] Would deploy Lua config -> ${TARGET_LUA} (mode 0644)"
    log_success "[DRY-RUN] Simulation completed. No system changes made."
    exit 0
fi

# Ensure destination directory exists
if [[ ! -d "${TARGET_DIR}" ]]; then
    log_info "Creating target directory: ${TARGET_DIR}"
    mkdir -p "${TARGET_DIR}"
fi

TIMESTAMP="$(date +%Y%m%d_%H%M%S)"

# Deploys $1 to $2 with mode $3. An identical target is left untouched; a
# different one is backed up first, so re-running never piles up backups.
deploy_file() {
    local source=$1 target=$2 mode=$3 backup

    if [[ -f "${target}" ]] && cmp -s "${source}" "${target}"; then
        if [[ "$(stat -c %a "${target}")" != "${mode#0}" ]]; then
            chmod "${mode}" "${target}"
            log_info "Mode restored to ${mode}: ${target}"
        else
            log_success "Unchanged: ${target}"
        fi
        return 0
    fi
    if [[ -f "${target}" ]]; then
        backup="${target}.bak_${TIMESTAMP}"
        cp -a "${target}" "${backup}"
        log_success "Backup preserved: ${backup}"
    fi
    install -m "${mode}" "${source}" "${target}"
    log_info "Deployed: ${target}"
}

log_info "Deploying '${SYSTEM_THEME_ID}' TTY startup palette script..."
deploy_file "${RENDERED_STARTUP}" "${TARGET_STARTUP}" 0755

log_info "Deploying '${SYSTEM_THEME_ID}' configuration (INI & Lua)..."
deploy_file "${RENDERED_INI}" "${TARGET_INI}" 0644
deploy_file "${RENDERED_LUA}" "${TARGET_LUA}" 0644

log_success "Configurations and startup scripts deployed to ${TARGET_DIR}."

# Service status and recommendations
DETECTED_SERVICE="$(find_ly_service || true)"
if [[ -n "${DETECTED_SERVICE}" ]]; then
    log_success "Service status: ${DETECTED_SERVICE}"
else
    log_info "To enable Ly on boot, run:"
    if [[ -f "/usr/lib/systemd/system/ly@.service" || -f "/lib/systemd/system/ly@.service" ]]; then
        printf '%b\n' "    ${BOLD}sudo systemctl enable ly@tty1.service${RESET}"
    else
        printf '%b\n' "    ${BOLD}sudo systemctl enable ly.service${RESET}"
    fi

    # Check for competing display managers
    for dm in sddm gdm lightdm greetd; do
        if command -v systemctl >/dev/null 2>&1 && systemctl is-enabled "${dm}.service" >/dev/null 2>&1; then
            log_warn "Conflicting display manager '${dm}.service' is currently enabled."
            log_warn "Disable it with: sudo systemctl disable ${dm}.service"
        fi
    done
fi

printf '%b\n' "\n${GREEN}${BOLD}✓ Ly display manager configuration complete!${RESET}"
printf '%b\n' "${BLUE}[NOTE]${RESET} Restart Ly (e.g. sudo systemctl restart ly@tty1.service) or reboot the machine"
printf "       to see the new '%s' palette and clock on your TTY.\n\n" "${SYSTEM_THEME_ID}"

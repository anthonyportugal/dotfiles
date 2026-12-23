#!/usr/bin/env bash
# ==============================================================================
# Limine Bootloader - Theme Palette Injector
# ==============================================================================
# Safely and idempotently applies a palette from themes/palettes/<id>.conf to
# limine.conf without altering kernel definitions, initramfs, UUIDs, or boot
# parameters. Creates a backup only when the resulting file actually changes.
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
# DOTFILES_LIMINE_BOOT_DIR only lets the test suite point at a scratch /boot.
BOOT_DIR="${DOTFILES_LIMINE_BOOT_DIR:-/boot}"

THEME_NAME="${SYSTEM_DEFAULT_THEME}"
THEME_EXPLICIT=false
CUSTOM_CONFIG_PATH=""
DRY_RUN=false
CHECK_ONLY=false
AUTO_ENROLL=false
TMP_CLEAN=""
TMP_FINAL=""

cleanup_tmp() {
    [[ -n "${TMP_CLEAN}" ]] && rm -f -- "${TMP_CLEAN}"
    [[ -n "${TMP_FINAL}" ]] && rm -f -- "${TMP_FINAL}"
    return 0
}
trap cleanup_tmp EXIT

log_info()    { printf "${BLUE}[INFO]${RESET} %s\n" "$*"; }
log_success() { printf "${GREEN}[OK]${RESET}   %s\n" "$*"; }
log_warn()    { printf "${YELLOW}[WARN]${RESET} %s\n" "$*"; }
log_error()   { printf "${RED}[ERROR]${RESET} %s\n" "$*"; }

usage() {
    cat <<USAGE
Usage: sudo $(basename "$0") [OPTIONS]

Options:
  -t, --theme <id>      Palette id from themes/palettes/ (or legacy: mauve, pink, blue)
  -c, --config <path>   Explicit path to limine.conf
  -n, --dry-run         Simulate actions without modifying files
  -k, --check           Audit current Limine configuration and bootloader files
  -e, --enroll          Run limine-enroll-config after applying (for Secure Boot)
  -h, --help            Show this help message

Description:
  Renders and applies a palette from themes/palettes/<id>.conf (default:
  catppuccin-mocha-mauve) to Limine's limine.conf.
  The script automatically locates the active configuration file in /boot,
  creates a timestamped backup (.bak_YYYYMMDD_HHMMSS) only when the file
  changes, and injects the theme headers non-destructively.
USAGE
}

# Parse options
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
        -c|--config)
            if [[ $# -lt 2 || -z "$2" ]]; then
                log_error "Missing value for $1"
                usage
                exit 1
            fi
            CUSTOM_CONFIG_PATH="$2"
            shift 2
            ;;
        -n|--dry-run)
            DRY_RUN=true
            shift
            ;;
        -k|--check)
            CHECK_ONLY=true
            shift
            ;;
        -e|--enroll)
            AUTO_ENROLL=true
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
printf '%b\n' "${BOLD}             Limine Bootloader - Theme Injector                 ${RESET}"
printf '%b\n\n' "${BOLD}================================================================${RESET}"

if ! system_load_palette "${THEME_NAME}"; then
    log_error "Could not load palette '${THEME_NAME}'."
    exit 1
fi

render_limine_theme() {
    local bg fg surface_strong accent
    local red green yellow blue magenta cyan
    local b_red b_green b_yellow b_blue b_magenta b_cyan b_white

    bg="$(system_color_raw background lower)"
    fg="$(system_color_raw foreground lower)"
    surface_strong="$(system_color_raw surface_strong lower)"
    accent="$(system_color_raw accent lower)"

    red="$(system_color_raw ansi_red lower)"
    green="$(system_color_raw ansi_green lower)"
    yellow="$(system_color_raw ansi_yellow lower)"
    blue="$(system_color_raw ansi_blue lower)"
    magenta="$(system_color_raw ansi_magenta lower)"
    cyan="$(system_color_raw ansi_cyan lower)"

    b_red="$(system_color_raw ansi_bright_red lower)"
    b_green="$(system_color_raw ansi_bright_green lower)"
    b_yellow="$(system_color_raw ansi_bright_yellow lower)"
    b_blue="$(system_color_raw ansi_bright_blue lower)"
    b_magenta="$(system_color_raw ansi_bright_magenta lower)"
    b_cyan="$(system_color_raw ansi_bright_cyan lower)"
    b_white="$(system_color_raw ansi_bright_white lower)"

    cat <<EOF
# === DOTFILES THEME START (${SYSTEM_THEME_ID}) ===
# Palette: ${SYSTEM_THEME_ID}
term_palette: ${bg};${red};${green};${yellow};${blue};${magenta};${cyan};${fg}
term_palette_bright: ${surface_strong};${b_red};${b_green};${b_yellow};${b_blue};${b_magenta};${b_cyan};${b_white}
term_background: ${bg}
term_foreground: ${fg}
term_background_bright: ${surface_strong}
term_foreground_bright: ${fg}
interface_branding_color: ${accent}
interface_help_color: ${accent}
interface_help_color_bright: ${accent}
# === DOTFILES THEME END ===
EOF
}

# Function to detect limine.conf location
find_limine_config() {
    if [[ -n "${CUSTOM_CONFIG_PATH}" ]]; then
        if [[ -f "${CUSTOM_CONFIG_PATH}" ]]; then
            echo "${CUSTOM_CONFIG_PATH}"
            return 0
        else
            log_error "Specified config file does not exist: ${CUSTOM_CONFIG_PATH}"
            return 1
        fi
    fi

    local candidates=(
        "${BOOT_DIR}/limine.conf"
        "${BOOT_DIR}/limine/limine.conf"
        "${BOOT_DIR}/efi/limine.conf"
        "${BOOT_DIR}/efi/limine/limine.conf"
        "${BOOT_DIR}/EFI/limine/limine.conf"
        "${BOOT_DIR}/EFI/BOOT/limine.conf"
    )

    for path in "${candidates[@]}"; do
        if [[ -f "${path}" ]]; then
            echo "${path}"
            return 0
        fi
    done

    return 1
}

TARGET_CONFIG="$(find_limine_config || true)"

# Audit/Check mode
if [[ "${CHECK_ONLY}" == true ]]; then
    log_info "Performing Limine audit..."
    if command -v limine >/dev/null 2>&1; then
        log_success "Limine CLI tool found: $(command -v limine)"
    elif command -v limine-entry-tool >/dev/null 2>&1; then
        log_success "CachyOS limine-entry-tool found: $(command -v limine-entry-tool)"
    else
        log_warn "Neither 'limine' nor 'limine-entry-tool' found in PATH."
    fi

    if [[ -n "${TARGET_CONFIG}" && -f "${TARGET_CONFIG}" ]]; then
        log_success "Active limine.conf found at: ${TARGET_CONFIG}"
        if [[ "${THEME_EXPLICIT}" == true ]]; then
            local_bg="$(system_color_raw background lower)"
            if grep -q "# === DOTFILES THEME START (${SYSTEM_THEME_ID}) ===" "${TARGET_CONFIG}" 2>/dev/null; then
                log_success "Theme '${SYSTEM_THEME_ID}' is already applied in ${TARGET_CONFIG}."
            elif grep -qi "^term_background: ${local_bg}$" "${TARGET_CONFIG}" 2>/dev/null; then
                log_success "Background matching '${SYSTEM_THEME_ID}' found in ${TARGET_CONFIG}."
            else
                log_info "Configured theme in ${TARGET_CONFIG} differs from '${SYSTEM_THEME_ID}'."
            fi
        elif grep -q '# === DOTFILES THEME START (' "${TARGET_CONFIG}" 2>/dev/null; then
            log_info "Configured theme: $(grep -m1 '# === DOTFILES THEME START (' "${TARGET_CONFIG}" | sed -E 's/.*\(([^)]+)\).*/\1/')"
        elif grep -q '# === CATPPUCCIN THEME START ===' "${TARGET_CONFIG}" 2>/dev/null; then
            log_info "Legacy Catppuccin theme block detected in ${TARGET_CONFIG}."
        else
            log_info "Configuration found, but default/other colors are currently used."
        fi
    elif [[ -z "${CUSTOM_CONFIG_PATH}" && "$(id -u)" -ne 0 && -d "${BOOT_DIR}" && ! -x "${BOOT_DIR}" ]]; then
        log_info "Cannot inspect ${BOOT_DIR} without root privileges. Run 'sudo $0 --check' to audit limine.conf."
    else
        log_warn "No limine.conf detected in standard ${BOOT_DIR} locations."
    fi
    exit 0
fi

# Ensure root privileges when modifying system boot files
if [[ "${DRY_RUN}" == false && "$(id -u)" -ne 0 ]]; then
    if [[ -z "${TARGET_CONFIG}" || ! -w "${TARGET_CONFIG}" ]]; then
        log_error "Modifying bootloader configurations requires root privileges."
        printf "\nPlease run with sudo:\n  sudo %s\n\n" "$0"
        exit 1
    fi
fi

if [[ -z "${TARGET_CONFIG}" ]]; then
    if [[ "${DRY_RUN}" == true ]]; then
        if [[ -z "${CUSTOM_CONFIG_PATH}" && "$(id -u)" -ne 0 && -d "${BOOT_DIR}" && ! -x "${BOOT_DIR}" ]]; then
            log_info "[DRY-RUN] Cannot inspect ${BOOT_DIR} without root privileges. Run with sudo to preview or apply limine.conf."
        else
            log_warn "[DRY-RUN] No active limine.conf found in standard ${BOOT_DIR} locations on this machine."
            log_info "[DRY-RUN] On a machine with Limine installed, it will automatically detect and patch ${BOOT_DIR}/limine.conf."
        fi
        exit 0
    fi
    log_error "Could not find 'limine.conf' in any standard /boot location."
    log_info "If your configuration is in a custom path or mounted ESP partition, pass it with:"
    printf "    %bsudo %s --config /path/to/limine.conf%b\n\n" "${BOLD}" "$0" "${RESET}"
    exit 1
fi

log_info "Target configuration: ${TARGET_CONFIG}"
log_info "Selected theme: ${SYSTEM_THEME_ID} (${SYSTEM_PALETTE_FILE})"

# Build candidate file before deciding whether a backup is needed
TMP_CLEAN="$(mktemp)"
TMP_FINAL="$(mktemp)"

# Remove any existing theme block (new or legacy Catppuccin) or standalone color options
sed -e '/# === CATPPUCCIN THEME START ===/,/# === CATPPUCCIN THEME END ===/d' \
    -e '/# === DOTFILES THEME START/,/# === DOTFILES THEME END ===/d' \
    -e '/^[[:space:]]*term_palette[[:space:]]*:/d' \
    -e '/^[[:space:]]*term_palette_bright[[:space:]]*:/d' \
    -e '/^[[:space:]]*term_background[[:space:]]*:/d' \
    -e '/^[[:space:]]*term_foreground[[:space:]]*:/d' \
    -e '/^[[:space:]]*term_background_bright[[:space:]]*:/d' \
    -e '/^[[:space:]]*term_foreground_bright[[:space:]]*:/d' \
    -e '/^[[:space:]]*interface_branding_color[[:space:]]*:/d' \
    -e '/^[[:space:]]*interface_help_color[[:space:]]*:/d' \
    -e '/^[[:space:]]*interface_help_color_bright[[:space:]]*:/d' \
    "${TARGET_CONFIG}" > "${TMP_CLEAN}"

{
    render_limine_theme
    echo ""
    sed '/./,$!d' "${TMP_CLEAN}"
} > "${TMP_FINAL}"

# Dry-run preview
if [[ "${DRY_RUN}" == true ]]; then
    log_info "[DRY-RUN] Target file: ${TARGET_CONFIG}"
    if cmp -s "${TMP_FINAL}" "${TARGET_CONFIG}"; then
        log_success "[DRY-RUN] No changes needed for ${TARGET_CONFIG} (no backup would be created)."
    else
        log_info "[DRY-RUN] Would create backup: ${TARGET_CONFIG}.bak_$(date +%Y%m%d_%H%M%S)"
    fi
    log_info "[DRY-RUN] Theme block to inject:"
    printf "\n%s\n" "--- THEME PREVIEW ---"
    render_limine_theme
    printf "%s\n\n" "--- END THEME PREVIEW ---"
    log_success "[DRY-RUN] Simulation completed. No boot files modified."
    exit 0
fi

# Skip backup and overwrite when the rendered configuration is unchanged
if cmp -s "${TMP_FINAL}" "${TARGET_CONFIG}"; then
    log_success "Unchanged: ${TARGET_CONFIG} (no backup created)."
    printf '%b\n' "\n${GREEN}${BOLD}✓ Limine bootloader theme is already up to date!${RESET}"
    exit 0
fi

# Create timestamped backup only when limine.conf changes
BACKUP_FILE="${TARGET_CONFIG}.bak_$(date +%Y%m%d_%H%M%S)"
log_info "Creating safety backup: ${BACKUP_FILE}"
cp -a "${TARGET_CONFIG}" "${BACKUP_FILE}"
log_success "Backup verified."

# Overwrite target configuration
cp "${TMP_FINAL}" "${TARGET_CONFIG}"
chmod 0644 "${TARGET_CONFIG}"

log_success "Theme '${SYSTEM_THEME_ID}' applied cleanly to ${TARGET_CONFIG}."

# Secure Boot check for CachyOS / Limine 11.2+
if command -v limine-enroll-config >/dev/null 2>&1; then
    if [[ "${AUTO_ENROLL}" == true ]]; then
        log_info "Enrolling updated configuration checksum with limine-enroll-config..."
        limine-enroll-config
        log_success "Secure Boot configuration checksum enrolled."
    else
        log_info "Note: If Secure Boot is enabled, update the config checksum by running:"
        printf '%b\n' "    ${BOLD}sudo limine-enroll-config${RESET}"
    fi
fi

printf '%b\n' "\n${GREEN}${BOLD}✓ Limine bootloader theme configuration complete!${RESET}"

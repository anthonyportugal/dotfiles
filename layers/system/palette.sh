# shellcheck shell=bash
# Strict schema-2 palette loader shared by layers/system installers (Ly, Limine).
# Parses themes/palettes/<id>.conf as key=value data; never sources palette files.

SYSTEM_LAYER_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SYSTEM_PALETTES_DIR="$(cd "${SYSTEM_LAYER_ROOT}/../.." && pwd)/themes/palettes"
SYSTEM_DEFAULT_THEME="catppuccin-mocha-mauve"
SYSTEM_THEME_NAME_PATTERN='^[a-z0-9]+(-[a-z0-9]+)*$'

declare -g SYSTEM_THEME_ID=""
declare -g SYSTEM_PALETTE_FILE=""
declare -gA SYSTEM_PALETTE=()

system_resolve_theme_id() {
    local input="${1:-${SYSTEM_DEFAULT_THEME}}"
    local resolved="${input}"

    case "${input}" in
        mauve) resolved="catppuccin-mocha-mauve" ;;
        pink)  resolved="catppuccin-mocha-pink" ;;
        blue)  resolved="catppuccin-mocha-blue" ;;
    esac

    if [[ ! "${resolved}" =~ ${SYSTEM_THEME_NAME_PATTERN} ]]; then
        printf 'Invalid theme id: %s\n' "${input}" >&2
        return 1
    fi

    if [[ ! -r "${SYSTEM_PALETTES_DIR}/${resolved}.conf" ]]; then
        printf 'Theme palette not found: %s (%s/%s.conf)\n' \
            "${input}" "${SYSTEM_PALETTES_DIR}" "${resolved}" >&2
        return 1
    fi

    printf '%s\n' "${resolved}"
}

system_load_palette() {
    local input="${1:-${SYSTEM_DEFAULT_THEME}}"
    local line key value
    local -a required_colors=(
        background
        surface_strong
        foreground
        accent
        urgent
        ansi_red
        ansi_green
        ansi_yellow
        ansi_blue
        ansi_magenta
        ansi_cyan
        ansi_bright_red
        ansi_bright_green
        ansi_bright_yellow
        ansi_bright_blue
        ansi_bright_magenta
        ansi_bright_cyan
        ansi_bright_white
    )

    SYSTEM_THEME_ID="$(system_resolve_theme_id "${input}")" || return 1
    SYSTEM_PALETTE_FILE="${SYSTEM_PALETTES_DIR}/${SYSTEM_THEME_ID}.conf"
    SYSTEM_PALETTE=()

    while IFS= read -r line || [[ -n "${line}" ]]; do
        [[ -n "${line}" && "${line}" != \#* ]] || continue
        if [[ "${line}" != *=* ]]; then
            printf 'Invalid line in palette %s: %s\n' "${SYSTEM_PALETTE_FILE}" "${line}" >&2
            return 1
        fi
        key="${line%%=*}"
        value="${line#*=}"
        if [[ ! "${key}" =~ ^[a-z_]+$ ]]; then
            printf 'Invalid key in palette %s: %s\n' "${SYSTEM_PALETTE_FILE}" "${key}" >&2
            return 1
        fi
        if [[ -n "${SYSTEM_PALETTE[${key}]+x}" ]]; then
            printf 'Duplicate key in palette %s: %s\n' "${SYSTEM_PALETTE_FILE}" "${key}" >&2
            return 1
        fi
        SYSTEM_PALETTE["${key}"]="${value}"
    done < "${SYSTEM_PALETTE_FILE}"

    if [[ "${SYSTEM_PALETTE[schema]:-}" != "2" ]]; then
        printf 'Unsupported palette schema in %s (expected 2)\n' "${SYSTEM_PALETTE_FILE}" >&2
        return 1
    fi
    if [[ "${SYSTEM_PALETTE[id]:-}" != "${SYSTEM_THEME_ID}" ]]; then
        printf 'Palette id mismatch in %s (got %s)\n' \
            "${SYSTEM_PALETTE_FILE}" "${SYSTEM_PALETTE[id]:-}" >&2
        return 1
    fi

    for key in "${required_colors[@]}"; do
        value="${SYSTEM_PALETTE[${key}]:-}"
        if [[ ! "${value}" =~ ^#[0-9a-fA-F]{6}$ ]]; then
            printf 'Missing or invalid color %s in %s: %s\n' \
                "${key}" "${SYSTEM_PALETTE_FILE}" "${value}" >&2
            return 1
        fi
    done
}

system_color_raw() {
    local key=$1
    local case_mode="${2:-lower}"
    local raw="${SYSTEM_PALETTE[${key}]#\#}"

    if [[ "${case_mode}" == "upper" ]]; then
        printf '%s\n' "${raw^^}"
    else
        printf '%s\n' "${raw,,}"
    fi
}

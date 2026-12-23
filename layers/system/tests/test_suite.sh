#!/usr/bin/env bash
# ==============================================================================
# dotfiles system layer - Automated Test Suite
# ==============================================================================
# Tests shell syntax, configuration validity, and bootloader idempotency in an
# isolated, unprivileged environment.
# ==============================================================================

set -euo pipefail

BOLD='\033[1m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
RED='\033[0;31m'
RESET='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

TOTAL_TESTS=0
PASSED_TESTS=0
FAILED_TESTS=0

pass() {
    TOTAL_TESTS=$(( TOTAL_TESTS + 1 ))
    PASSED_TESTS=$(( PASSED_TESTS + 1 ))
    printf '%b\n' "${GREEN}[PASS]${RESET} $*"
}

fail() {
    TOTAL_TESTS=$(( TOTAL_TESTS + 1 ))
    FAILED_TESTS=$(( FAILED_TESTS + 1 ))
    printf '%b\n' "${RED}[FAIL]${RESET} $*"
}

printf '%b\n' "\n${BOLD}================================================================${RESET}"
printf '%b\n' "${BOLD}         Running dotfiles system Automated Test Suite           ${RESET}"
printf '%b\n\n' "${BOLD}================================================================${RESET}"

# ------------------------------------------------------------------------------
# 1. Shell Script Syntax Validation (bash -n)
# ------------------------------------------------------------------------------
printf '%b\n' "${BLUE}==> 1. Validating Shell Script Syntax (bash -n)...${RESET}"

for script in install.sh palette.sh ly/setup.sh ly/startup.sh limine/setup.sh dns/setup.sh; do
    if bash -n "${REPO_DIR}/${script}"; then
        pass "Syntax valid: ${script}"
    else
        fail "Syntax error in: ${script}"
    fi
done

# ------------------------------------------------------------------------------
# 2. Lua Syntax Validation (if luajit or lua is available)
# ------------------------------------------------------------------------------
printf '%b\n' "\n${BLUE}==> 2. Validating Lua Configuration Syntax...${RESET}"

if command -v luajit >/dev/null 2>&1; then
    TMP_BYTECODE="$(mktemp)"
    if luajit -b "${REPO_DIR}/ly/config.lua" "${TMP_BYTECODE}" 2>/dev/null; then
        pass "Lua syntax valid: ly/config.lua (checked with luajit)"
    else
        fail "Lua syntax error in: ly/config.lua"
    fi
    rm -f "${TMP_BYTECODE}"
elif command -v lua >/dev/null 2>&1; then
    if lua -e "dofile('${REPO_DIR}/ly/config.lua')" >/dev/null 2>&1; then
        pass "Lua syntax valid: ly/config.lua (checked with lua)"
    else
        fail "Lua syntax error in: ly/config.lua"
    fi
else
    pass "Lua syntax check skipped (neither luajit nor lua found in PATH)"
fi

# ------------------------------------------------------------------------------
# 3. Ly Configuration & Startup Palette Assertions
# ------------------------------------------------------------------------------
printf '%b\n' "\n${BLUE}==> 3. Verifying Ly Theme & Startup Configuration...${RESET}"

LY_INI="${REPO_DIR}/ly/config.ini"
if grep -q "start_cmd = /etc/ly/startup.sh" "${LY_INI}" && \
   grep -q "bigclock = en" "${LY_INI}" && \
   grep -q "full_color = false" "${LY_INI}" && \
   grep -q "bg = 0x00000001" "${LY_INI}" && \
   grep -q "fg = 0x00000008" "${LY_INI}" && \
   grep -q "border_fg = 0x00000006" "${LY_INI}" && \
   grep -q "error_fg = 0x01000002" "${LY_INI}"; then
    pass "Ly config.ini uses 8-color TTY slot indices and expected clock settings"
else
    fail "Ly config.ini is missing required 8-color TTY options or bigclock"
fi

LY_STARTUP="${REPO_DIR}/ly/startup.sh"
if grep -q "BLACK=\"1E1E2E\"" "${LY_STARTUP}" && \
   grep -q "DARK_MAGENTA=\"CBA6F7\"" "${LY_STARTUP}" && \
   grep -q "LIGHT_GRAY=\"CDD6F4\"" "${LY_STARTUP}"; then
    pass "Ly startup.sh contains 16-color Catppuccin Mocha TTY escape palette"
else
    fail "Ly startup.sh does not declare the expected Catppuccin Mocha TTY colors"
fi

if grep -q 'restart_cmd = "/sbin/shutdown -r now"' "${REPO_DIR}/ly/config.lua" && \
   ! grep -q 'restart_cmd = "/etc/ly/startup.sh"' "${REPO_DIR}/ly/config.lua"; then
    pass "Ly config.lua uses /sbin/shutdown -r now for restart_cmd"
else
    fail "Ly config.lua has an invalid restart_cmd"
fi

# ------------------------------------------------------------------------------
# 4. Palette Resolution Assertions
# ------------------------------------------------------------------------------
printf '%b\n' "\n${BLUE}==> 4. Verifying Shared Palette Resolution...${RESET}"

for variant in mauve pink blue sanctuary-compline-amber; do
    if bash -c 'source "$1"; system_load_palette "$2"' _ "${REPO_DIR}/palette.sh" "${variant}" >/dev/null 2>&1; then
        pass "Palette resolves and validates: ${variant}"
    else
        fail "Palette failed to resolve or validate: ${variant}"
    fi
done

# ------------------------------------------------------------------------------
# 5. Bootloader Idempotency & Safety Mock Test
# ------------------------------------------------------------------------------
printf '%b\n' "\n${BLUE}==> 5. Testing Limine Palette Injection & Strict Idempotency...${RESET}"

MOCK_DIR="$(mktemp -d)"
MOCK_CONF="${MOCK_DIR}/limine.conf"

cat <<'INNER_EOF' > "${MOCK_CONF}"
timeout: 5
default_entry: 1

/CachyOS Linux
    protocol: linux
    kernel_path: boot():/vmlinuz-linux-cachyos
    kernel_cmdline: root=UUID=847a988d-784f-4ba9-a78b-90f6707f18b3 rw quiet splash
    module_path: boot():/initramfs-linux-cachyos.img

/CachyOS Linux (fallback)
    protocol: linux
    kernel_path: boot():/vmlinuz-linux-cachyos
    kernel_cmdline: root=UUID=847a988d-784f-4ba9-a78b-90f6707f18b3 rw
    module_path: boot():/initramfs-linux-cachyos-fallback.img
INNER_EOF

# Pass 1: Apply Mauve theme
"${REPO_DIR}/limine/setup.sh" --config "${MOCK_CONF}" --theme mauve >/dev/null

if grep -q "interface_branding_color: cba6f7" "${MOCK_CONF}" && \
   grep -q "root=UUID=847a988d-784f-4ba9-a78b-90f6707f18b3" "${MOCK_CONF}"; then
    pass "Pass 1: Theme applied cleanly and kernel UUIDs preserved"
else
    fail "Pass 1: Injected theme failed or corrupted kernel entries"
fi

# Pass 2: Re-apply Pink theme over Mauve
"${REPO_DIR}/limine/setup.sh" --config "${MOCK_CONF}" --theme pink >/dev/null

COUNT_START="$(grep -c "# === DOTFILES THEME START (" "${MOCK_CONF}" || true)"
if [[ "${COUNT_START}" -eq 1 ]] && \
   grep -q "interface_branding_color: f5c2e7" "${MOCK_CONF}" && \
   ! grep -q "cba6f7" "${MOCK_CONF}"; then
    pass "Pass 2: Replaced theme cleanly without duplicate blocks (idempotent)"
else
    fail "Pass 2: Theme injection caused block duplication or failed to replace previous palette"
fi

# Pass 3: Re-apply Blue theme over Pink
"${REPO_DIR}/limine/setup.sh" --config "${MOCK_CONF}" --theme blue >/dev/null

COUNT_START_3="$(grep -c "# === DOTFILES THEME START (" "${MOCK_CONF}" || true)"
if [[ "${COUNT_START_3}" -eq 1 ]] && \
   grep -q "interface_branding_color: 89b4fa" "${MOCK_CONF}" && \
   grep -q "/CachyOS Linux (fallback)" "${MOCK_CONF}"; then
    pass "Pass 3: Multiple successive theme switches verified 100% idempotent"
else
    fail "Pass 3: Repeated theme switches resulted in corrupted boot configuration"
fi

# Pass 4: Apply Sanctuary palette and verify unchanged re-apply creates no backup
"${REPO_DIR}/limine/setup.sh" --config "${MOCK_CONF}" --theme sanctuary-compline-amber >/dev/null
BACKUPS_BEFORE="$(find "${MOCK_DIR}" -name 'limine.conf.bak_*' | wc -l)"
"${REPO_DIR}/limine/setup.sh" --config "${MOCK_CONF}" --theme sanctuary-compline-amber >/dev/null
BACKUPS_AFTER="$(find "${MOCK_DIR}" -name 'limine.conf.bak_*' | wc -l)"

if grep -q "# === DOTFILES THEME START (sanctuary-compline-amber) ===" "${MOCK_CONF}" && \
   grep -q "term_background: 0f1217" "${MOCK_CONF}" && \
   grep -q "interface_branding_color: f6af57" "${MOCK_CONF}" && \
   [[ "${BACKUPS_BEFORE}" -eq "${BACKUPS_AFTER}" ]]; then
    pass "Pass 4: Sanctuary applied and unchanged re-apply created no extra backup"
else
    fail "Pass 4: Sanctuary rendering failed or duplicate backup created (${BACKUPS_BEFORE} -> ${BACKUPS_AFTER})"
fi

# Pass 5: Legacy Catppuccin block is replaced cleanly without duplicates
cat <<'INNER_EOF' > "${MOCK_DIR}/legacy.conf"
# === CATPPUCCIN THEME START ===
term_background: 1e1e2e
interface_branding_color: cba6f7
# === CATPPUCCIN THEME END ===

timeout: 5
INNER_EOF
"${REPO_DIR}/limine/setup.sh" --config "${MOCK_DIR}/legacy.conf" --theme sanctuary-compline-amber >/dev/null
if ! grep -q "CATPPUCCIN THEME START" "${MOCK_DIR}/legacy.conf" && \
   [[ "$(grep -c "# === DOTFILES THEME START (" "${MOCK_DIR}/legacy.conf" || true)" -eq 1 ]] && \
   grep -q "timeout: 5" "${MOCK_DIR}/legacy.conf"; then
    pass "Pass 5: Legacy Catppuccin Limine block migrated cleanly"
else
    fail "Pass 5: Legacy Catppuccin Limine block was not cleanly replaced"
fi

# Invalid theme ids fail safely (path traversal and unknown palette)
if "${REPO_DIR}/limine/setup.sh" --config "${MOCK_CONF}" --theme "../etc/passwd" >/dev/null 2>&1 || \
   "${REPO_DIR}/limine/setup.sh" --config "${MOCK_CONF}" --theme nonexistent-palette >/dev/null 2>&1; then
    fail "Limine accepted an invalid theme id"
else
    pass "Limine rejects invalid and traversal theme ids"
fi

# Unsearchable /boot (e.g. 0700 root:root ESP) reports INFO instead of a false WARN
if [[ "$(id -u)" -ne 0 ]]; then
    LOCKED_BOOT="${MOCK_DIR}/locked-boot"
    EMPTY_BOOT="${MOCK_DIR}/empty-boot"
    mkdir -p "${LOCKED_BOOT}" "${EMPTY_BOOT}"
    chmod 0000 "${LOCKED_BOOT}"
    locked_check="$(DOTFILES_LIMINE_BOOT_DIR="${LOCKED_BOOT}" "${REPO_DIR}/limine/setup.sh" --check 2>&1 || true)"
    locked_dry="$(DOTFILES_LIMINE_BOOT_DIR="${LOCKED_BOOT}" "${REPO_DIR}/limine/setup.sh" --dry-run 2>&1 || true)"
    empty_check="$(DOTFILES_LIMINE_BOOT_DIR="${EMPTY_BOOT}" "${REPO_DIR}/limine/setup.sh" --check 2>&1 || true)"
    chmod 0755 "${LOCKED_BOOT}"
    if [[ "${locked_check}" == *"Cannot inspect ${LOCKED_BOOT} without root privileges"* ]] && \
       [[ "${locked_check}" != *"No limine.conf detected"* ]] && \
       [[ "${locked_dry}" == *"Cannot inspect ${LOCKED_BOOT} without root privileges"* ]] && \
       [[ "${empty_check}" == *"No limine.conf detected in standard ${EMPTY_BOOT} locations."* ]]; then
        pass "Limine distinguishes unreadable /boot from missing limine.conf"
    else
        fail "Limine did not distinguish unreadable /boot from missing limine.conf"
    fi
fi

rm -rf "${MOCK_DIR}"

# ------------------------------------------------------------------------------
# 6. Verifying DNS-over-TLS (DoT) Configuration & Scripts
# ------------------------------------------------------------------------------
printf '%b\n' "\n${BLUE}==> 6. Verifying DNS-over-TLS Configuration & Scripts...${RESET}"

for provider in quad9 cloudflare cloudflare-security adguard mullvad; do
    if [[ -f "${REPO_DIR}/dns/providers/${provider}.conf" ]]; then
        if grep -q "DNSOverTLS=yes" "${REPO_DIR}/dns/providers/${provider}.conf"; then
            pass "DNS provider preset valid: ${provider}.conf"
        else
            fail "DNS provider ${provider}.conf missing DNSOverTLS=yes"
        fi
    else
        fail "dns/providers/${provider}.conf not found"
    fi
done

if "${REPO_DIR}/dns/setup.sh" --check < /dev/null >/dev/null 2>&1; then
    pass "DNS installer --check flag executed successfully"
else
    fail "DNS installer --check flag failed"
fi

# Ly deploys into a scratch target and only backs up a file that changes.
LY_TARGET="$(mktemp -d)"
ly_deploy() {
    DOTFILES_LY_TARGET_DIR="${LY_TARGET}" "${REPO_DIR}/ly/setup.sh" < /dev/null > /dev/null 2>&1
}
ly_backups() {
    find "${LY_TARGET}" -name '*.bak_*' | wc -l
}
if ly_deploy \
    && diff -u <(sed 's/^# Palette: .*/# Palette: catppuccin-mocha-mauve/' "${REPO_DIR}/ly/config.ini") "${LY_TARGET}/config.ini" >/dev/null \
    && [[ "$(ly_backups)" -eq 0 ]]; then
    pass "Ly deploys its configuration into an empty target without backups"
else
    fail "Ly did not deploy cleanly into an empty target"
fi
if ly_deploy && [[ "$(ly_backups)" -eq 0 ]]; then
    pass "Ly re-deploy of unchanged files creates no backups"
else
    fail "Ly re-deploy created $(ly_backups) backup(s) for unchanged files"
fi
chmod 0644 "${LY_TARGET}/startup.sh"
if ly_deploy && [[ "$(stat -c %a "${LY_TARGET}/startup.sh")" == 755 && "$(ly_backups)" -eq 0 ]]; then
    pass "Ly restores the startup.sh mode without a backup"
else
    fail "Ly did not restore the startup.sh mode (now $(stat -c %a "${LY_TARGET}/startup.sh"))"
fi
printf 'edited=1\n' >> "${LY_TARGET}/config.ini"
if ly_deploy && [[ "$(find "${LY_TARGET}" -name 'config.ini.bak_*' | wc -l)" -eq 1 && "$(ly_backups)" -eq 1 ]] \
    && diff -u <(sed 's/^# Palette: .*/# Palette: catppuccin-mocha-mauve/' "${REPO_DIR}/ly/config.ini") "${LY_TARGET}/config.ini" >/dev/null; then
    pass "Ly backs up and restores only the changed file"
else
    fail "Ly did not back up exactly the changed file"
fi
if DOTFILES_LY_TARGET_DIR="${LY_TARGET}" "${REPO_DIR}/ly/setup.sh" --theme sanctuary-compline-amber < /dev/null > /dev/null 2>&1 \
    && grep -qx '# Palette: sanctuary-compline-amber' "${LY_TARGET}/config.ini" \
    && grep -qx 'full_color = false' "${LY_TARGET}/config.ini" \
    && grep -qx 'border_fg = 0x00000006' "${LY_TARGET}/config.ini" \
    && grep -qx -- '-- Palette: sanctuary-compline-amber' "${LY_TARGET}/config.lua" \
    && grep -q 'full_color = false,' "${LY_TARGET}/config.lua" \
    && grep -q 'border_fg = 0x00000006,' "${LY_TARGET}/config.lua" \
    && grep -q 'BLACK="0F1217"' "${LY_TARGET}/startup.sh" \
    && grep -q 'DARK_RED="FCA59F"' "${LY_TARGET}/startup.sh" \
    && grep -q 'DARK_MAGENTA="F6AF57"' "${LY_TARGET}/startup.sh" \
    && grep -q 'LIGHT_GRAY="EEE7D9"' "${LY_TARGET}/startup.sh"; then
    pass "Ly renders Sanctuary palette into startup.sh with 8-color VT config"
else
    fail "Ly did not render Sanctuary palette correctly"
fi
LY_BACKUPS_BEFORE="$(ly_backups)"
if DOTFILES_LY_TARGET_DIR="${LY_TARGET}" "${REPO_DIR}/ly/setup.sh" --theme sanctuary-compline-amber < /dev/null > /dev/null 2>&1 \
    && [[ "$(ly_backups)" -eq "${LY_BACKUPS_BEFORE}" ]]; then
    pass "Ly re-deploy with same Sanctuary theme creates no extra backups"
else
    fail "Ly re-deploy with same Sanctuary theme created extra backups"
fi
if DOTFILES_LY_TARGET_DIR="${LY_TARGET}" "${REPO_DIR}/ly/setup.sh" --theme "../etc/passwd" < /dev/null >/dev/null 2>&1; then
    fail "Ly accepted an invalid theme id"
else
    pass "Ly rejects invalid and traversal theme ids"
fi
rm -rf "${LY_TARGET}"

# --check names the provider from its DNS= servers, not its FallbackDNS.
DNS_AUDIT_DIR="$(mktemp -d)"
for entry in quad9:Quad9 cloudflare:"Cloudflare Standard" cloudflare-security:"Cloudflare Security" \
    adguard:AdGuard mullvad:Mullvad custom:Custom; do
    provider="${entry%%:*}"
    expected="${entry#*:}"
    if [[ "${provider}" == custom ]]; then
        printf '[Resolve]\nDNS=45.90.28.0#test.nextdns.io\nFallbackDNS=1.1.1.1#cloudflare-dns.com\nDNSOverTLS=yes\n' \
            > "${DNS_AUDIT_DIR}/dns_over_tls.conf"
    else
        cp "${REPO_DIR}/dns/providers/${provider}.conf" "${DNS_AUDIT_DIR}/dns_over_tls.conf"
    fi
    audit=$(DOTFILES_DNS_TARGET_DIR="${DNS_AUDIT_DIR}" "${REPO_DIR}/dns/setup.sh" --check < /dev/null 2>&1 || true)
    if [[ "${audit}" == *"Configured provider: ${expected}"* ]]; then
        pass "DNS --check identifies ${provider} as ${expected}"
    else
        fail "DNS --check misidentified ${provider}: $(grep 'Configured provider' <<< "${audit}" || printf 'none')"
    fi
done
rm -rf "${DNS_AUDIT_DIR}"

if "${REPO_DIR}/dns/setup.sh" --dry-run -p quad9 < /dev/null >/dev/null 2>&1; then
    pass "DNS installer --dry-run (Quad9 default) executed without errors"
else
    fail "DNS installer --dry-run (Quad9 default) returned an error"
fi

if "${REPO_DIR}/dns/setup.sh" --dry-run -p cloudflare < /dev/null >/dev/null 2>&1; then
    pass "DNS installer --dry-run (Cloudflare) executed without errors"
else
    fail "DNS installer --dry-run (Cloudflare) returned an error"
fi

if "${REPO_DIR}/dns/setup.sh" --dry-run -p cloudflare-security < /dev/null >/dev/null 2>&1; then
    pass "DNS installer --dry-run (Cloudflare Security) executed without errors"
else
    fail "DNS installer --dry-run (Cloudflare Security) returned an error"
fi

if "${REPO_DIR}/dns/setup.sh" --dry-run --custom "45.90.28.0#test.nextdns.io" < /dev/null >/dev/null 2>&1; then
    pass "DNS installer --dry-run (Custom NextDNS) executed without errors"
else
    fail "DNS installer --dry-run (Custom) returned an error"
fi

# ------------------------------------------------------------------------------
# 7. Diagnostic, Composable & Dry-Run CLI Flags
# ------------------------------------------------------------------------------
printf '%b\n' "\n${BLUE}==> 7. Testing Diagnostic, Composable & Dry-Run Flags...${RESET}"

if "${REPO_DIR}/install.sh" --check < /dev/null >/dev/null 2>&1; then
    pass "Master installer --check flag executed successfully"
else
    fail "Master installer --check flag failed"
fi

if "${REPO_DIR}/install.sh" --dry-run --all < /dev/null >/dev/null 2>&1; then
    pass "Master installer --dry-run --all executed without errors"
else
    fail "Master installer --dry-run --all returned an error"
fi

if "${REPO_DIR}/install.sh" --dry-run -l -d < /dev/null >/dev/null 2>&1; then
    pass "Master installer composable flags (-l -d: Ly + DNS) executed without errors"
else
    fail "Master installer composable flags (-l -d) returned an error"
fi

if "${REPO_DIR}/install.sh" --dry-run -b -d -p adguard < /dev/null >/dev/null 2>&1; then
    pass "Master installer composable flags (-b -d -p adguard: Limine + AdGuard) executed without errors"
else
    fail "Master installer composable flags (-b -d -p adguard) returned an error"
fi

if "${REPO_DIR}/install.sh" --help < /dev/null >/dev/null 2>&1; then
    pass "Master installer --help flag executed successfully"
else
    fail "Master installer --help flag failed"
fi

# ------------------------------------------------------------------------------
# Final Test Summary
# ------------------------------------------------------------------------------
printf '%b\n' "\n${BOLD}================================================================${RESET}"
printf '%b\n' "${BOLD}                         Test Results                           ${RESET}"
printf '%b\n' "${BOLD}================================================================${RESET}"
printf "Total Tests:   %d\n" "${TOTAL_TESTS}"
printf '%b\n' "Passed Tests:  ${GREEN}${PASSED_TESTS}${RESET}"
printf '%b\n' "Failed Tests:  ${RED}${FAILED_TESTS}${RESET}"

if [[ "${FAILED_TESTS}" -eq 0 ]]; then
    printf '%b\n\n' "\n${GREEN}${BOLD}✓ All test assertions passed successfully!${RESET}"
    exit 0
else
    printf '%b\n\n' "\n${RED}${BOLD}✗ Some tests failed. Please review the output above.${RESET}"
    exit 1
fi

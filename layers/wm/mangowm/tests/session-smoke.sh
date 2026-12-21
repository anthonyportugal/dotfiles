#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
DOTFILES="$REPO_ROOT/../../../bin/dotfiles"
TEST_ROOT=''
LOCK_PID=''
# The session checks export HOME=$TARGET; doctor and unlink run with the real
# HOME so the target is never mistaken for the current user's home.
ORIGINAL_HOME=$HOME
ORIGINAL_PATH=$PATH

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

cleanup() {
  if [[ "$LOCK_PID" =~ ^[0-9]+$ ]]; then
    kill "$LOCK_PID" 2>/dev/null || true
  fi
  [[ -n "$TEST_ROOT" && "$TEST_ROOT" == /tmp/mangowm-session-smoke.* ]] || return 0
  find "$TEST_ROOT" -mindepth 1 -delete
  find "$TEST_ROOT" -depth -type d -empty -delete
}
trap cleanup EXIT

for command_name in stow jq shellcheck sha256sum; do
  command -v "$command_name" >/dev/null 2>&1 || fail "falta $command_name"
done

TEST_ROOT=$(mktemp -d /tmp/mangowm-session-smoke.XXXXXX)
TARGET="$TEST_ROOT/home with spaces"
STATE="$TEST_ROOT/state"
RUNTIME="$TEST_ROOT/runtime"
FAKE_BIN="$TEST_ROOT/fake-bin"
LOG="$TEST_ROOT/commands.log"
SERVICE_STATE="$TEST_ROOT/recording.state"
MEDIA_ROOT="$TEST_ROOT/media"
mkdir -p "$TARGET" "$STATE" "$RUNTIME" "$FAKE_BIN" "$MEDIA_ROOT"
: > "$LOG"
: > "$SERVICE_STATE"
HOME_STATE_BEFORE=$(git -C "$REPO_ROOT" status --porcelain --ignored -- home)

"$DOTFILES" bootstrap --profile core --wm mangowm --wm-profile desktop \
  --stow-only --target "$TARGET" --apply >/dev/null 2>&1

for managed_path in \
  .config/mango/config.conf \
  .config/mango/conf.d/50-desktop.conf \
  .config/waybar/config.json \
  .config/waybar/modules.json \
  .config/wlogout/layout \
  .config/swayidle/config \
  .config/xdg-desktop-portal/mango-portals.conf \
  .local/bin/mango-theme \
  .local/bin/dotfiles-theme \
  .local/bin/mangowm-session \
  .local/lib/mangowm/brightness \
  .local/lib/mangowm/color-picker \
  .local/lib/mangowm/keyboard \
  .local/lib/mangowm/notifications \
  .local/lib/mangowm/quick-settings \
  .local/lib/mangowm/recording \
  .local/lib/mangowm/updates \
  .local/lib/mangowm/wallpaper; do
  [[ -L "$TARGET/$managed_path" ]] || fail "falta el enlace $managed_path"
done

# The WM only ships templates: they are stowed for the shared engine, and the
# reload hook is executable.
for template in mango.conf foot.ini fuzzel.ini mako.conf swaylock.conf \
  waybar.css wlogout.css icons/logout.svg xdg-config/satty/config.toml; do
  [[ -f "$TARGET/.local/share/dotfiles/theme/templates/mangowm/$template" ]] || \
    fail "falta la plantilla mangowm/$template"
done
[[ -x "$TARGET/.local/share/dotfiles/theme/reload.d/mangowm" ]] || \
  fail 'falta el hook de recarga reload.d/mangowm'

# mango-theme forwards to the shared engine: rendering is reproducible,
# immutable and only writes in XDG state.
theme_env=(env -u DOTFILES_THEME HOME="$TARGET" XDG_STATE_HOME="$STATE"
  XDG_DATA_HOME="$TARGET/.local/share" XDG_CONFIG_HOME="$TARGET/.config")
first_revision=$("${theme_env[@]}" "$TARGET/.local/bin/mango-theme" render)
first_link=$(readlink -- "$STATE/dotfiles/theme/current")
second_revision=$("${theme_env[@]}" "$TARGET/.local/bin/mango-theme")
second_link=$(readlink -- "$STATE/dotfiles/theme/current")
[[ "$first_revision" == "$second_revision" && "$first_link" == "$second_link" ]] || \
  fail 'el renderer no fue idempotente'
[[ ! -e "$STATE/mangowm/theme" ]] || fail 'se renderizó en la ruta antigua mangowm/theme'
[[ ! -e "$REPO_ROOT/.local/state" ]] || fail 'el renderer contaminó el checkout'
[[ "$(git -C "$REPO_ROOT" status --porcelain --ignored -- home)" == "$HOME_STATE_BEFORE" ]] || \
  fail 'el renderer escribió dentro del paquete Stow'
grep -Fxq 'accent_name=pink' "$first_revision/metadata" || \
  fail 'el tema activo no conserva Pink'
grep -Fxq 'ignore-empty-password' "$first_revision/mangowm/swaylock.conf" || \
  fail 'Swaylock permite passwords vacíos'
grep -Fq '#f5c2e7' "$first_revision/mangowm/waybar.css" || \
  fail 'Waybar no recibió el acento rosa'
grep -Eq '^(default-fill-shapes|corner-roundness)[[:space:]]*=' \
  "$first_revision/mangowm/xdg-config/satty/config.toml" && \
  fail 'Satty usa claves eliminadas en v0.23.0 bajo [general]'
awk '
  /^\[style\][[:space:]]*$/ { in_style = 1; next }
  /^\[/ { in_style = 0 }
  in_style && /^fill = false$/ { has_fill = 1 }
  in_style && /^corner-radius = 8$/ { has_radius = 1 }
  END { exit !(has_fill && has_radius) }
' "$first_revision/mangowm/xdg-config/satty/config.toml" || \
  fail 'Satty no define fill y corner-radius bajo [style]'
if command -v foot >/dev/null 2>&1; then
  foot --config="$first_revision/mangowm/foot.ini" --check-config || \
    fail 'Foot rechazó el adaptador generado'
fi

jq empty "$TARGET/.config/waybar/config.json" || \
  fail 'Waybar no contiene JSON válido'
[[ $(sed -n '/[^[:space:]]/ { s/^[[:space:]]*//; s/\(.\).*/\1/; p; q; }' \
  "$TARGET/.config/wlogout/layout") == '{' ]] || \
  fail 'wlogout recibió un array en lugar de un stream de objetos JSON'
jq -s -e '
  length == 4 and
  all(.[];
    type == "object" and
    (.label as $label |
      ["logout", "suspend", "reboot", "shutdown"] | index($label)) != null and
    (.action | type == "string" and length > 0) and
    (.text | type == "string" and length > 0) and
    (.keybind | type == "string" and length == 1)
  )
' "$TARGET/.config/wlogout/layout" >/dev/null || \
  fail 'el stream JSON de wlogout no cumple su contrato'
grep -Fxq 'org.freedesktop.impl.portal.ScreenCast=wlr' \
  "$TARGET/.config/xdg-desktop-portal/mango-portals.conf" || \
  fail 'el routing de ScreenCast no selecciona wlr'
[[ $(grep -Rh '^bindl=SUPER,L,' "$TARGET/.config/mango/conf.d" | wc -l) == 1 ]] || \
  fail 'el binding de lock no es único'
[[ $(tail -n 1 "$TARGET/.config/mango/config.conf") == \
   'source-optional=./config.local.conf' ]] || \
  fail 'el override local no tiene la última precedencia'

mapfile -d '' shell_files < <(find \
  "$REPO_ROOT/hooks" "$REPO_ROOT/home" "$REPO_ROOT/tests" \
  -type f -perm -u+x -print0)
shellcheck -x "${shell_files[@]}"

# Todos los procesos y herramientas externas se reemplazan por dobles. La
# prueba inspecciona composición sin necesitar Wayland ni tocar el host.
for command_name in \
  blueman-manager bluetui brightnessctl dbus-update-activation-environment foot fuzzel gammastep grim magick mako \
  mango mmsg notify-send pgrep pkill playerctl powerprofilesctl satty slurp \
  swaybg swayidle systemctl systemd-run waybar wf-recorder wl-copy wlogout wlopm \
  overskride rfkill wpctl xdg-open xdg-user-dir; do
  case "$command_name" in
    systemctl|systemd-run|dbus-update-activation-environment)
      ln -s "$REPO_ROOT/tests/fakes/session-control" "$FAKE_BIN/$command_name"
      ;;
    *)
      ln -s "$REPO_ROOT/tests/fakes/desktop-command" "$FAKE_BIN/$command_name"
      ;;
  esac
done
ln -s "$REPO_ROOT/tests/fakes/swaylock" "$FAKE_BIN/swaylock"

export HOME="$TARGET"
export XDG_CONFIG_HOME="$TARGET/.config"
export XDG_STATE_HOME="$STATE"
export XDG_DATA_HOME="$TARGET/.local/share"
export XDG_RUNTIME_DIR="$RUNTIME"
export MANGOWM_TEST_LOG="$LOG"
export MANGOWM_TEST_SERVICE_STATE="$SERVICE_STATE"
export MANGOWM_TEST_MEDIA_ROOT="$MEDIA_ROOT"
export PATH="$FAKE_BIN:/usr/bin"

# The desktop layer the WM requires installs the base prefer-dark entrypoint.
# Swap it for a double so session-start never reaches the host's gsettings, and
# restore the managed link afterwards.
PREFERENCES="$TARGET/.local/lib/dotfiles/session-preferences"
[[ -L "$PREFERENCES" ]] || fail 'la capa desktop no enlazó session-preferences'
managed_preferences=$(readlink -- "$PREFERENCES")
ln -sfn "$REPO_ROOT/tests/fakes/desktop-command" "$PREFERENCES"

"$TARGET/.local/lib/mangowm/session-start"
for unit_name in mangowm-mako mangowm-swayidle mangowm-swaybg mangowm-waybar; do
  grep -q -- "--unit=$unit_name" "$LOG" || fail "session-start no inició $unit_name"
done
grep -q 'WAYLAND_DISPLAY.*XDG_CURRENT_DESKTOP' "$LOG" || \
  fail 'session-start no importó el entorno Wayland'
grep -q '^dbus-update-activation-environment .*XCURSOR_THEME XCURSOR_SIZE' "$LOG" || \
  fail 'session-start no importó el cursor del tema (XCURSOR_THEME/XCURSOR_SIZE)'

grep -q '^session-preferences apply ' "$LOG" || \
  fail 'session-start no consumió el contrato de preferencias de la capa desktop'
ln -sfn "$managed_preferences" "$PREFERENCES"

"$TARGET/.local/lib/mangowm/lock"
read -r LOCK_PID < "$RUNTIME/mangowm/swaylock.pid"
kill -0 "$LOCK_PID" 2>/dev/null || fail 'el lock salió antes de estar activo'
"$TARGET/.local/lib/mangowm/lock"
[[ $(grep -c '^swaylock ' "$LOG") == 1 ]] || fail 'el wrapper duplicó Swaylock'

# Manual idle inhibition suppresses idle lock and screen-off, but never stops
# swayidle (so before-sleep still fires) and never suppresses an explicit lock.
kill "$LOCK_PID" 2>/dev/null || true
wait "$LOCK_PID" 2>/dev/null || true
rm -f "$RUNTIME/mangowm/swaylock.pid"

[[ $("$TARGET/.local/lib/mangowm/idle-inhibit" status) == active ]] || \
  fail 'idle-inhibit no inició en estado active sin archivo de estado'
log_lines=$(wc -l < "$LOG")
"$TARGET/.local/lib/mangowm/idle-inhibit" toggle
idle_log=$(tail -n +"$((log_lines + 1))" "$LOG")
if grep -q '^systemctl --user stop mangowm-swayidle' <<< "$idle_log"; then
  fail "idle-inhibit detuvo mangowm-swayidle y desactivó before-sleep: $idle_log"
fi
[[ $("$TARGET/.local/lib/mangowm/idle-inhibit" status) == inhibited ]] || \
  fail 'idle-inhibit no reportó el estado inhibited'

log_lines=$(wc -l < "$LOG")
"$TARGET/.local/lib/mangowm/lock" --idle
"$TARGET/.local/lib/mangowm/screen-off"
idle_log=$(tail -n +"$((log_lines + 1))" "$LOG")
if grep -qE '^(swaylock|wlopm --off) ' <<< "$idle_log"; then
  fail "con inhibidor activo se ejecutó bloqueo o apagado por inactividad: $idle_log"
fi

log_lines=$(wc -l < "$LOG")
"$TARGET/.local/lib/mangowm/lock"
read -r LOCK_PID < "$RUNTIME/mangowm/swaylock.pid"
kill -0 "$LOCK_PID" 2>/dev/null || fail 'el bloqueo explícito no inició con el inhibidor activo'
idle_log=$(tail -n +"$((log_lines + 1))" "$LOG")
grep -q '^swaylock ' <<< "$idle_log" || \
  fail "con inhibidor activo no se ejecutó el bloqueo explícito (before-sleep/Super+L): $idle_log"
kill "$LOCK_PID" 2>/dev/null || true
wait "$LOCK_PID" 2>/dev/null || true
rm -f "$RUNTIME/mangowm/swaylock.pid"

"$TARGET/.local/lib/mangowm/idle-inhibit" toggle
[[ $("$TARGET/.local/lib/mangowm/idle-inhibit" status) == active ]] || \
  fail 'idle-inhibit no volvió al estado active al desactivarlo'
log_lines=$(wc -l < "$LOG")
"$TARGET/.local/lib/mangowm/lock" --idle
read -r LOCK_PID < "$RUNTIME/mangowm/swaylock.pid"
kill -0 "$LOCK_PID" 2>/dev/null || fail 'lock --idle no inició tras desactivar el inhibidor'
"$TARGET/.local/lib/mangowm/screen-off"
idle_log=$(tail -n +"$((log_lines + 1))" "$LOG")
grep -q '^swaylock ' <<< "$idle_log" || fail "lock --idle no lanzó swaylock tras desactivar el inhibidor: $idle_log"
grep -q '^wlopm --off' <<< "$idle_log" || fail "screen-off no apagó la pantalla tras desactivar el inhibidor: $idle_log"
kill "$LOCK_PID" 2>/dev/null || true
wait "$LOCK_PID" 2>/dev/null || true
rm -f "$RUNTIME/mangowm/swaylock.pid"

"$TARGET/.local/lib/mangowm/screenshot" region
"$TARGET/.local/lib/mangowm/screenshot" clipboard
"$TARGET/.local/lib/mangowm/screenshot" annotate
[[ $(grep -c 'satty .*--output-filename' "$LOG") == 2 ]] || \
  fail 'las capturas region/annotate no llegaron a Satty'
grep -q '^wl-copy .*--type.*image/png' "$LOG" || fail 'la captura no llegó al clipboard'
grep -Fqx "bind=SUPER+SHIFT,S,spawn,\$HOME/.local/lib/mangowm/screenshot annotate" \
  "$TARGET/.config/mango/conf.d/50-desktop.conf" || \
  fail 'falta el atajo explícito Super+Shift+S para anotar'
grep -Fqx "bind=SUPER,R,spawn,\$HOME/.local/lib/mangowm/recording toggle" \
  "$TARGET/.config/mango/conf.d/50-desktop.conf" || \
  fail 'falta el atajo Super+R para grabar en 50-desktop.conf'
grep -Fqx "bind=NONE,XF86MonBrightnessUp,spawn,\$HOME/.local/lib/mangowm/brightness up" \
  "$TARGET/.config/mango/conf.d/50-desktop.conf" || \
  fail 'falta el atajo XF86MonBrightnessUp en 50-desktop.conf'
grep -Fqx "bind=SUPER,P,spawn,\$HOME/.local/lib/mangowm/color-picker" \
  "$TARGET/.config/mango/conf.d/50-desktop.conf" || \
  fail 'falta el atajo Super+P para color-picker en 50-desktop.conf'
"$TARGET/.local/lib/mangowm/color-picker"
grep -q '^wl-copy .*--type.*text/plain' "$LOG" || fail 'el color no llegó al clipboard'


"$TARGET/.local/lib/mangowm/night-light" on
log_lines=$(wc -l < "$LOG")
"$TARGET/.local/lib/mangowm/night-light" off
night_off_log=$(tail -n +"$((log_lines + 1))" "$LOG")
grep -q '^pkill .*gammastep' <<< "$night_off_log" || \
  fail "night-light off no invocó pkill para gammastep: $night_off_log"
grep -q '^gammastep -x ' <<< "$night_off_log" || \
  fail "night-light off no reseteó la rampa con gammastep -x: $night_off_log"
grep -q '^pkill .*waybar' <<< "$night_off_log" || \
  fail "night-light off no refrescó waybar mediante señal: $night_off_log"
# The Waybar bluetooth icon stays native; a click opens bluetui in the
# floating terminal through the terminal helper.
waybar_modules="$TARGET/.config/waybar/modules.json"
[[ $(jq -r '.bluetooth."format-on"' "$waybar_modules") == '󰂯' ]] || fail 'waybar perdió el icono de bluetooth'
bluetooth_click=$(jq -r '.bluetooth["on-click"]' "$waybar_modules")
sh -c "$bluetooth_click"
grep -q '^foot --config=[^ ]*/mangowm/foot\.ini --app-id=floating-terminal bluetui $' "$LOG" || \
  fail "el clic de bluetooth no abrió bluetui en el terminal: $bluetooth_click"
# Without bluetui (manifest not applied yet) the click explains what is
# missing instead of opening a terminal that closes at once.
mv -- "$FAKE_BIN/bluetui" "$FAKE_BIN/bluetui.off"
log_lines=$(wc -l < "$LOG")
# The host's /usr/bin minus bluetui, so a bluetui installed there is not found.
no_bluetui_bin="$TEST_ROOT/no-bluetui-bin"
mkdir -p "$no_bluetui_bin"
for host_command in /usr/bin/*; do
  [[ "${host_command##*/}" == bluetui ]] || ln -s "$host_command" "$no_bluetui_bin/"
done
PATH="$FAKE_BIN:$no_bluetui_bin" sh -c "$bluetooth_click" || true
click_log=$(tail -n +"$((log_lines + 1))" "$LOG")
grep -q '^notify-send .*bluetui' <<< "$click_log" || fail "el clic sin bluetui no avisó: $click_log"
if grep -q '^foot .*bluetui' <<< "$click_log"; then
  fail 'el clic sin bluetui abrió el terminal igualmente'
fi
mv -- "$FAKE_BIN/bluetui.off" "$FAKE_BIN/bluetui"
# A soft-blocked radio is unblocked first (bluetui exits at once on it); a
# hard-blocked one only explains itself.
log_lines=$(wc -l < "$LOG")
MANGOWM_TEST_RFKILL=soft sh -c "$bluetooth_click"
click_log=$(tail -n +"$((log_lines + 1))" "$LOG")
grep -q '^rfkill unblock bluetooth' <<< "$click_log" || fail "no se desbloqueó el bluetooth: $click_log"
grep -q '^foot .*bluetui' <<< "$click_log" || fail "tras desbloquear no se abrió bluetui: $click_log"
log_lines=$(wc -l < "$LOG")
MANGOWM_TEST_RFKILL=hard sh -c "$bluetooth_click" || true
click_log=$(tail -n +"$((log_lines + 1))" "$LOG")
grep -q '^notify-send .*hardware' <<< "$click_log" || fail "el bloqueo por hardware no avisó: $click_log"
if grep -qE '^(foot|rfkill unblock)' <<< "$click_log"; then
  fail "con bloqueo por hardware se intentó abrir o desbloquear: $click_log"
fi
"$TARGET/.local/lib/mangowm/brightness" up
"$TARGET/.local/lib/mangowm/media" play-pause
"$TARGET/.local/lib/mangowm/volume" mute
"$TARGET/.local/lib/mangowm/recording" start
[[ $("$TARGET/.local/lib/mangowm/recording" status) == recording ]] || \
  fail 'la grabación no cambió a activa'
recording_json=$("$TARGET/.local/lib/mangowm/recording" waybar)
jq empty <<< "$recording_json" || fail 'recording waybar no devolvió JSON válido al estar activo'
[[ "$recording_json" == *'󰻃 REC'* ]] || fail 'recording waybar no incluyó icono y texto REC'
"$TARGET/.local/lib/mangowm/recording" stop
[[ $("$TARGET/.local/lib/mangowm/recording" status) == stopped ]] || \
  fail 'la grabación no cambió a detenida'
stopped_recording_json=$("$TARGET/.local/lib/mangowm/recording" waybar)
jq empty <<< "$stopped_recording_json" || fail 'recording waybar no devolvió JSON válido al estar inactivo'
[[ "$stopped_recording_json" == *'"text":""'* ]] || fail 'recording waybar no ocultó el texto al detenerse'

[[ $("$TARGET/.local/lib/mangowm/keyboard" get) == "US" ]] || \
  fail 'keyboard get no devolvió el layout por defecto US'
jq empty < <("$TARGET/.local/lib/mangowm/keyboard" status) || \
  fail 'keyboard status no devolvió JSON válido'
grep -Fqx "xkb_rules_options=grp:alt_space_toggle" \
  "$TARGET/.config/mango/conf.d/20-input.conf" || \
  fail 'falta la opción xkb_rules_options=grp:alt_space_toggle para alternar layout'

mkdir -p "$TARGET/Pictures/Wallpapers"
touch "$TARGET/Pictures/Wallpapers/sample.png"
"$TARGET/.local/lib/mangowm/wallpaper" set "$TARGET/Pictures/Wallpapers/sample.png"
[[ -f "$STATE/mangowm/wallpaper" ]] || fail 'wallpaper set no guardó el estado'
"$TARGET/.local/lib/mangowm/wallpaper" restore
"$TARGET/.local/lib/mangowm/wallpaper" select
"$TARGET/.local/lib/mangowm/wallpaper" clear
[[ ! -f "$STATE/mangowm/wallpaper" ]] || fail 'wallpaper clear no eliminó el estado'
grep -Fqx "bind=SUPER,W,spawn,\$HOME/.local/lib/mangowm/wallpaper select" \
  "$TARGET/.config/mango/conf.d/50-desktop.conf" || \
  fail 'falta el atajo Super+W para seleccionar wallpaper'
grep -Fqx "bind=SUPER+SHIFT,B,spawn,\$HOME/.local/lib/mangowm/bluetooth" \
  "$TARGET/.config/mango/conf.d/50-desktop.conf" || \
  fail 'falta el atajo Super+Shift+B para abrir bluetui'
grep -Fq 'Super + Shift + B ' "$TARGET/.local/lib/mangowm/keybinds" || \
  fail 'la ayuda de atajos no muestra Super+Shift+B'

# Super+T cycles a short list of layouts; Super+Shift+T and the Waybar module
# open a picker with every layout mango reports.
grep -Fqx 'circle_layout=dwindle,tile,monocle' "$TARGET/.config/mango/conf.d/30-layout.conf" || \
  fail 'Super+T no tiene una lista corta de layouts (circle_layout)'
grep -Fqx "bind=SUPER+SHIFT,T,spawn,\$HOME/.local/lib/mangowm/layout" \
  "$TARGET/.config/mango/conf.d/40-bindings.conf" || fail 'falta el atajo Super+Shift+T para elegir layout'
grep -Fq 'Super + Shift + T ' "$TARGET/.local/lib/mangowm/keybinds" || \
  fail 'la ayuda de atajos no muestra Super+Shift+T'
grep -Fq 'Dwindle / Tiling' "$TARGET/.local/lib/mangowm/keybinds" && \
  fail 'la ayuda de Super+T no refleja los layouts que alterna'
jq -e 'all(.[]; ."modules-left" | index("mango/layout"))' "$TARGET/.config/waybar/config.json" >/dev/null || \
  fail 'Waybar no muestra el layout de mango'
[[ $(jq -r '."mango/layout"."on-click"' "$TARGET/.config/waybar/modules.json") == \
   "\$HOME/.local/lib/mangowm/layout" ]] || fail 'el módulo de layout no abre el selector'
: > "$LOG"
MANGOWM_TEST_FUZZEL_PICK=1 MANGOWM_TEST_FUZZEL_ROWS="$TEST_ROOT/layout-rows" \
  "$TARGET/.local/lib/mangowm/layout" || fail 'el selector de layouts falló'
grep -Fq 'mmsg dispatch setlayout\,scroller' "$LOG" || \
  fail "el selector no aplicó el layout elegido: $(<"$LOG")"
grep -Fq 'fuzzel ' "$LOG" || fail 'el selector de layouts no abrió fuzzel'
grep -Fq '● dwindle (DW)' "$TEST_ROOT/layout-rows" || \
  fail "el selector no marcó el layout actual: $(<"$TEST_ROOT/layout-rows")"
grep -Fq '  tile (T)' "$TEST_ROOT/layout-rows" || fail 'el selector no listó los demás layouts'
: > "$LOG"
"$TARGET/.local/lib/mangowm/layout" || fail 'el selector de layouts falló al cerrarlo'
grep -Fq 'fuzzel ' "$LOG" || fail 'el selector no llegó a abrir el menú antes de cerrarse'
grep -Fq 'setlayout' "$LOG" && fail 'el selector aplicó un layout sin elegir ninguno'
# Without jq the picker reports it instead of passing for a dismissed menu.
NO_JQ="$TEST_ROOT/no-jq"
mkdir -p "$NO_JQ"
for tool in bash cat; do ln -sf "$(command -v "$tool")" "$NO_JQ/$tool"; done
: > "$LOG"
status=0
PATH="$FAKE_BIN:$NO_JQ" "$TARGET/.local/lib/mangowm/layout" >/dev/null 2>&1 || status=$?
(( status != 0 )) || fail 'sin jq el selector terminó como si se hubiera cerrado'
grep -Fq 'notify-send' "$LOG" || fail 'sin jq el selector no avisó del componente que falta'

HOME="$ORIGINAL_HOME" PATH="$ORIGINAL_PATH" "$DOTFILES" doctor --profile core --wm mangowm \
  --wm-profile desktop --stow-only --target "$TARGET" >/dev/null 2>&1 || fail 'doctor falló tras la sesión'
HOME="$ORIGINAL_HOME" PATH="$ORIGINAL_PATH" "$DOTFILES" unlink --profile core --wm mangowm \
  --wm-profile desktop --stow-only --target "$TARGET" --apply >/dev/null 2>&1
[[ ! -e "$TARGET/.config/mango/config.conf" ]] || fail 'unlink dejó enlaces de sesión'

printf 'OK: sesión, tema y wrappers MangoWM validados\n'

#!/usr/bin/env bash
# Verify that the MiniOS desktop matches the saved customization.
# Exits 0 if all checks pass, 1 otherwise.

set -uo pipefail

FAILURES=0
PASSES=0

pass() { printf 'PASS  %s\n' "$*"; PASSES=$((PASSES + 1)); }
fail() { printf 'FAIL  %s\n' "$*" >&2; FAILURES=$((FAILURES + 1)); }

check_eq() {
    local label="$1" expected="$2" actual="$3"
    if [[ "$actual" == "$expected" ]]; then
        pass "$label = $actual"
    else
        fail "$label = $actual (expected $expected)"
    fi
}

check_contains() {
    local label="$1" needle="$2" haystack="$3"
    if [[ "$haystack" == *"$needle"* ]]; then
        pass "$label contains $needle"
    else
        fail "$label missing $needle"
    fi
}

if [[ -z ${DISPLAY:-} && -S /tmp/.X11-unix/X0 ]]; then
    export DISPLAY=:0.0
fi
if [[ -z ${XDG_RUNTIME_DIR:-} && -d "/run/user/$(id -u)" ]]; then
    export XDG_RUNTIME_DIR="/run/user/$(id -u)"
fi
if [[ -z ${DBUS_SESSION_BUS_ADDRESS:-} && -S "/run/user/$(id -u)/bus" ]]; then
    export DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus"
fi

echo "== Files and assets =="
if [[ -f "$HOME/.local/share/themes/Nordic-darker/index.theme" ]]; then
    pass "Nordic-darker theme installed"
else
    fail "Nordic-darker theme missing at ~/.local/share/themes/Nordic-darker"
fi

if [[ -f /usr/share/icons/Papirus-Dark/index.theme || -f "$HOME/.local/share/icons/Papirus-Dark/index.theme" ]]; then
    pass "Papirus-Dark icon theme installed"
else
    fail "Papirus-Dark icon theme missing"
fi

if command -v fc-list >/dev/null 2>&1; then
    FONTS="$(fc-list : family style 2>/dev/null | grep -i 'JetBrains Mono' || true)"
    check_contains "JetBrains Mono installed" "JetBrains Mono" "$FONTS"
    if grep -qi 'Light' <<<"$FONTS"; then
        pass "JetBrains Mono Light style available"
    else
        fail "JetBrains Mono Light style missing"
    fi
    if fc-list : family 2>/dev/null | grep -qi '^Inter\|Inter'; then
        pass "Inter font available"
    else
        fail "Inter font missing"
    fi
else
    fail "fc-list not found"
fi

PICTURES_DIR="$(xdg-user-dir PICTURES 2>/dev/null || true)"
if [[ -z ${PICTURES_DIR:-} || "$PICTURES_DIR" == "$HOME" ]]; then
    PICTURES_DIR="$HOME/Pictures"
fi
WALLPAPER="$PICTURES_DIR/Wallpapers/nord_valley.png"
if [[ -f "$WALLPAPER" ]]; then
    pass "Wallpaper installed at $WALLPAPER"
else
    fail "Wallpaper missing at $WALLPAPER"
fi

if [[ -f "$HOME/.config/gtk-3.0/gtk.css" ]] && grep -q '\.xfce4-panel\.panel\.panel' "$HOME/.config/gtk-3.0/gtk.css"; then
    pass "Custom GTK panel stylesheet installed"
else
    fail "Custom GTK panel stylesheet missing or incomplete"
fi

echo "== Terminal / Alacritty =="
if command -v alacritty >/dev/null 2>&1; then
    pass "Alacritty installed"
else
    fail "Alacritty not installed"
fi

if [[ -f "$HOME/.config/alacritty/alacritty.toml" ]] && grep -q '#2E3440' "$HOME/.config/alacritty/alacritty.toml"; then
    pass "Alacritty Nord theme config installed"
else
    fail "Alacritty Nord theme config missing"
fi

if [[ -f "$HOME/.local/share/xfce4/helpers/alacritty.desktop" || -f /usr/share/xfce4/helpers/alacritty.desktop ]]; then
    pass "XFCE Alacritty terminal helper installed"
else
    fail "XFCE Alacritty terminal helper missing"
fi

if [[ -f "$HOME/.config/xfce4/helpers.rc" ]] && grep -qx 'TerminalEmulator=alacritty' "$HOME/.config/xfce4/helpers.rc"; then
    pass "XFCE default terminal is Alacritty"
else
    fail "XFCE default terminal is not Alacritty in helpers.rc"
fi

if command -v update-alternatives >/dev/null 2>&1 && command -v alacritty >/dev/null 2>&1; then
    alacritty_bin="$(command -v alacritty)"
    if update-alternatives --list x-terminal-emulator 2>/dev/null | grep -qx "$alacritty_bin"; then
        alt_current="$(update-alternatives --query x-terminal-emulator 2>/dev/null | sed -n 's/^Value: //p' | head -n1)"
        check_eq "x-terminal-emulator alternative" "$alacritty_bin" "$alt_current"
    fi
fi

echo "== XFCE settings =="
if ! command -v xfconf-query >/dev/null 2>&1; then
    fail "xfconf-query not found"
else
    q() { xfconf-query -c "$1" -p "$2" 2>/dev/null || true; }
    check_eq "xsettings ThemeName" "Nordic-darker" "$(q xsettings /Net/ThemeName)"
    check_eq "xsettings IconThemeName" "Papirus-Dark" "$(q xsettings /Net/IconThemeName)"
    check_eq "xsettings FontName" "JetBrains Mono 9" "$(q xsettings /Gtk/FontName)"
    check_eq "xsettings MonospaceFontName" "JetBrains Mono 9" "$(q xsettings /Gtk/MonospaceFontName)"
    check_eq "xsettings CursorThemeName" "Breeze_Light" "$(q xsettings /Gtk/CursorThemeName)"
    check_eq "xsettings CursorThemeSize" "24" "$(q xsettings /Gtk/CursorThemeSize)"
    check_eq "xfwm4 theme" "Nordic-darker" "$(q xfwm4 /general/theme)"
    check_eq "xfwm4 title_font" "Inter Bold 9" "$(q xfwm4 /general/title_font)"
    check_eq "xfwm4 button_layout" "|HMC" "$(q xfwm4 /general/button_layout)"
    check_eq "xfce4-panel top panel size" "24" "$(q xfce4-panel /panels/panel-2/size)"
    check_eq "xfce4-panel whiskermenu" "whiskermenu" "$(q xfce4-panel /plugins/plugin-24)"
    check_eq "xfce4-panel clock time" "clock" "$(q xfce4-panel /plugins/plugin-20)"
    check_eq "xfce4-panel clock date" "clock" "$(q xfce4-panel /plugins/plugin-25)"
    check_eq "xfwm4 workspace count" "4" "$(q xfwm4 /general/workspace_count)"
    check_contains "xfce4-panel panel-2 configured" "panel-2" "$(xfconf-query -c xfce4-panel -p /panels -lv 2>/dev/null || true)"
    if xfconf-query -c xfce4-panel -p /panels/panel-1 >/dev/null 2>&1; then
        fail "old default panel-1 still exists"
    else
        pass "old default panel-1 removed"
    fi
    check_eq "desktop icon style" "0" "$(q xfce4-desktop /desktop-icons/style)"

    if [[ -n ${DISPLAY:-} ]] && command -v xrandr >/dev/null 2>&1; then
        OUTPUT="$(xrandr --listmonitors 2>/dev/null | awk 'NR==2 {print $2}' | sed 's/^[+*]*//' || true)"
        if [[ -n $OUTPUT ]]; then
            ACTIVE_WP="$(q xfce4-desktop "/backdrop/screen0/monitor${OUTPUT}/workspace0/last-image")"
            check_eq "active monitor wallpaper" "$WALLPAPER" "$ACTIVE_WP"
        fi
    fi
fi

echo "== Plank dock =="
if command -v gsettings >/dev/null 2>&1; then
    schema_path="net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/"
    check_eq "Plank theme" "Transparent" "$(gsettings get "$schema_path" theme 2>/dev/null | tr -d "'" || true)"
    check_eq "Plank position" "bottom" "$(gsettings get "$schema_path" position 2>/dev/null | tr -d "'" || true)"
    check_eq "Plank icon-size" "48" "$(gsettings get "$schema_path" icon-size 2>/dev/null || true)"
    check_eq "Plank alignment" "center" "$(gsettings get "$schema_path" alignment 2>/dev/null | tr -d "'" || true)"
    ITEMS="$(gsettings get "$schema_path" dock-items 2>/dev/null || true)"
    if [[ "$ITEMS" == "@as []" || "$ITEMS" == "[]" ]]; then
        fail "Plank dock-items is empty"
    else
        pass "Plank dock-items configured: $ITEMS"
    fi
else
    fail "gsettings not found"
fi

if [[ -f "$HOME/.config/autostart/Plank.desktop" ]]; then
    pass "Plank autostart installed"
else
    fail "Plank autostart missing"
fi
if [[ -n ${DISPLAY:-} ]] && command -v pgrep >/dev/null 2>&1; then
    if pgrep -x plank >/dev/null 2>&1; then
        pass "Plank is running"
    else
        fail "Plank is not running"
    fi
fi

if [[ -n ${DISPLAY:-} ]] && command -v pgrep >/dev/null 2>&1; then
    if pgrep -x xfce4-panel >/dev/null 2>&1; then
        pass "xfce4-panel is running"
    else
        fail "xfce4-panel is not running"
    fi
fi

echo
if (( FAILURES == 0 )); then
    echo "All checks passed ($PASSES)."
    exit 0
else
    echo "$FAILURES check(s) failed, $PASSES passed." >&2
    exit 1
fi

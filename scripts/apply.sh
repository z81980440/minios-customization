#!/usr/bin/env bash
# Apply the saved XFCE desktop customization (MiniOS reference look) to any
# Linux XFCE desktop.
#
# Usage:
#   ./scripts/apply.sh [--dry-run] [--no-packages] [--no-restart] [--install-dock-apps]
#
# Safe to re-run. Existing appearance files are backed up under
# ~/.local/state/minios-customization/backups/ before being replaced.
# No credentials, browser profiles, SSH keys, or OpenCode service files are read.

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
ASSETS_DIR="$REPO_ROOT/assets"
CONFIG_DIR="$REPO_ROOT/config"

DRY_RUN=0
NO_PACKAGES=0
NO_RESTART=0
INSTALL_DOCK_APPS=0
PM_UPDATED=0

usage() {
    cat <<'EOF'
Apply the saved XFCE desktop customization to the current XFCE desktop.

Works on MiniOS and other Linux XFCE desktops (apt, dnf, yum, pacman,
zypper, or apk). Missing packages are installed best-effort; bundled theme,
fonts, wallpaper, and configs are always local.

Options:
  --dry-run             Print actions without changing anything
  --no-packages         Do not install missing system packages (alias: --no-apt)
  --no-restart          Write configs but do not restart desktop components
  --install-dock-apps   Also install optional dock apps (VLC, OBS Studio, Chrome)
                        when they are missing
  -h, --help            Show this help
EOF
}

for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        --no-packages|--no-apt) NO_PACKAGES=1 ;;
        --no-restart) NO_RESTART=1 ;;
        --install-dock-apps) INSTALL_DOCK_APPS=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "error: unknown option: $arg" >&2; usage >&2; exit 2 ;;
    esac
done

log() { printf '==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
run() {
    if (( DRY_RUN )); then
        printf '+'
        printf ' %q' "$@"
        printf '\n'
    else
        "$@"
    fi
}

if [[ ${EUID:-$(id -u)} -eq 0 ]]; then
    echo "error: run this script as the normal desktop user, not as root/sudo." >&2
    echo "       The script uses sudo only for system package installation." >&2
    exit 1
fi
: "${HOME:?HOME must be set}"

# Make xfconf/plank/gsettings apply to the live desktop when run from OpenCode.
if [[ -z ${DISPLAY:-} && -S /tmp/.X11-unix/X0 ]]; then
    export DISPLAY=:0.0
fi
if [[ -z ${XDG_RUNTIME_DIR:-} && -d "/run/user/$(id -u)" ]]; then
    export XDG_RUNTIME_DIR="/run/user/$(id -u)"
fi
if [[ -z ${DBUS_SESSION_BUS_ADDRESS:-} && -S "/run/user/$(id -u)/bus" ]]; then
    export DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus"
fi

# Verify the repository assets are present before touching the system.
for required in \
    "$ASSETS_DIR/themes/Nordic-darker/index.theme" \
    "$ASSETS_DIR/fonts/JetBrainsMono-2.304/JetBrainsMono-Regular.ttf" \
    "$ASSETS_DIR/fonts/Inter/Inter-Bold.otf" \
    "$ASSETS_DIR/wallpapers/nord_valley.png" \
    "$CONFIG_DIR/alacritty/alacritty.toml" \
    "$CONFIG_DIR/gtk-3.0/gtk.css" \
    "$CONFIG_DIR/xfce4/helpers/alacritty.desktop" \
    "$CONFIG_DIR/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml" \
    "$CONFIG_DIR/xfce4/xfconf/xfce-perchannel-xml/xfwm4.xml" \
    "$CONFIG_DIR/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml" \
    "$CONFIG_DIR/autostart/Plank.desktop" \
    "$SCRIPT_DIR/xfconf_import.py"; do
    if [[ ! -e "$required" ]]; then
        echo "error: missing repository asset: $required" >&2
        exit 1
    fi
done

detect_package_manager() {
    local pm
    for pm in apt-get dnf yum pacman zypper apk; do
        if command -v "$pm" >/dev/null 2>&1; then
            printf '%s\n' "$pm"
            return 0
        fi
    done
    return 1
}

pm_update() {
    local pm="$1"
    if (( DRY_RUN )); then
        printf '+ sudo %s update\n' "$pm"
        return 0
    fi
    case "$pm" in
        apt-get) sudo apt-get update ;;
        pacman) sudo pacman -Sy --noconfirm ;;
        *) : ;;
    esac
}

pm_install() {
    local pm="$1"
    shift
    if (( DRY_RUN )); then
        printf '+ sudo %s install' "$pm"
        printf ' %q' "$@"
        printf '\n'
        return 0
    fi
    case "$pm" in
        apt-get) sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$@" ;;
        dnf) sudo dnf install -y "$@" ;;
        yum) sudo yum install -y "$@" ;;
        pacman) sudo pacman -S --needed --noconfirm "$@" ;;
        zypper) sudo zypper install -y "$@" ;;
        apk) sudo apk add "$@" ;;
        *) return 1 ;;
    esac
}

pm_prepare() {
    local pm="$1"
    if [[ "$pm" == "apt-get" && $PM_UPDATED -eq 0 ]]; then
        pm_update "$pm" || warn "package index update failed; continuing"
        PM_UPDATED=1
    fi
    if [[ "$pm" == "pacman" && $PM_UPDATED -eq 0 ]]; then
        pm_update "$pm" || warn "package index update failed; continuing"
        PM_UPDATED=1
    fi
}

missing_dependencies() {
    if [[ ! -f /usr/share/icons/Papirus-Dark/index.theme && ! -f "$HOME/.local/share/icons/Papirus-Dark/index.theme" ]]; then
        printf '%s\n' "papirus-icon-theme"
    fi
    if ! command -v plank >/dev/null 2>&1; then
        printf '%s\n' "plank"
    fi
    if [[ ! -d /usr/share/icons/Breeze_Light && ! -d "$HOME/.local/share/icons/Breeze_Light" ]]; then
        printf '%s\n' "breeze-cursor-theme"
    fi
    if ! command -v alacritty >/dev/null 2>&1; then
        printf '%s\n' "alacritty"
    fi
}

package_candidates() {
    local pm="$1" logical="$2"
    case "$pm:$logical" in
        *:papirus-icon-theme) printf '%s\n' papirus-icon-theme ;;
        *:plank) printf '%s\n' plank ;;
        *:alacritty) printf '%s\n' alacritty ;;
        apt-get:breeze-cursor-theme) printf '%s\n' breeze-cursor-theme breeze-icon-theme ;;
        dnf:breeze-cursor-theme|yum:breeze-cursor-theme|zypper:breeze-cursor-theme)
            printf '%s\n' breeze-cursor-theme breeze-icon-theme breeze breeze5-cursors ;;
        pacman:breeze-cursor-theme) printf '%s\n' breeze-cursors breeze-icons breeze ;;
        apk:breeze-cursor-theme) printf '%s\n' breeze breeze-cursors breeze-icons ;;
        *) printf '%s\n' "$logical" ;;
    esac
}

install_named_packages() {
    local packages=("$@")
    local pm
    if (( NO_PACKAGES )); then
        warn "missing packages (skipped due to --no-packages): ${packages[*]}"
        return 1
    fi
    pm="$(detect_package_manager)" || {
        warn "no supported package manager found; install manually: ${packages[*]}"
        return 1
    }
    pm_prepare "$pm"
    local pkg failed=0
    for pkg in "${packages[@]}"; do
        if ! pm_install "$pm" "$pkg"; then
            warn "failed to install package '$pkg' with $pm"
            failed=1
        fi
    done
    return "$failed"
}

ensure_dependencies() {
    local missing=()
    mapfile -t missing < <(missing_dependencies)
    if (( ${#missing[@]} == 0 )); then
        return 0
    fi
    if (( NO_PACKAGES )); then
        warn "missing dependencies (skipped due to --no-packages): ${missing[*]}"
        return 1
    fi
    local pm
    pm="$(detect_package_manager)" || {
        warn "no supported package manager found; missing dependencies: ${missing[*]}"
        return 1
    }
    pm_prepare "$pm"
    log "Installing missing dependencies with $pm: ${missing[*]}"
    local logical candidate failed=0
    local -a candidates=()
    for logical in "${missing[@]}"; do
        mapfile -t candidates < <(package_candidates "$pm" "$logical")
        local installed=0
        for candidate in "${candidates[@]}"; do
            if pm_install "$pm" "$candidate"; then
                installed=1
                break
            fi
            warn "package '$candidate' failed; trying next fallback for $logical"
        done
        if (( ! installed )); then
            warn "could not install '$logical' with $pm; install it manually if needed"
            failed=1
        fi
    done
    return "$failed"
}

install_dock_apps() {
    log "Installing optional dock applications (VLC, OBS Studio, Google Chrome)"
    install_named_packages vlc obs-studio || true

    if [[ -f /usr/share/applications/com.google.Chrome.desktop ]]; then
        return 0
    fi
    if (( DRY_RUN )); then
        echo '+ download and install google-chrome-stable_current_amd64.deb'
        return 0
    fi
    if (( NO_PACKAGES )); then
        warn "Google Chrome is missing (skipped due to --no-packages)"
        return 0
    fi
    local pm
    pm="$(detect_package_manager || true)"
    case "$pm" in
        apt-get|dnf|yum) ;;
        *)
            warn "Google Chrome .deb install is apt/dnf-only; install Chrome manually for the full dock"
            return 0
            ;;
    esac
    local tmpdir
    tmpdir="$(mktemp -d)"
    if curl -fsSL https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb \
        -o "$tmpdir/google-chrome-stable_current_amd64.deb"; then
        if [[ "$pm" == "apt-get" ]]; then
            sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$tmpdir/google-chrome-stable_current_amd64.deb" || \
                warn "Google Chrome installation failed; dock will omit Chrome"
        else
            sudo "$pm" install -y "$tmpdir/google-chrome-stable_current_amd64.deb" || \
                warn "Google Chrome installation failed; dock will omit Chrome"
        fi
    else
        warn "could not download Google Chrome; dock will omit Chrome"
    fi
    rm -rf "$tmpdir"
}

backup_existing() {
    local stamp backup_dir
    stamp="$(date +%Y%m%d-%H%M%S)"
    backup_dir="$HOME/.local/state/minios-customization/backups/$stamp"
    if (( DRY_RUN )); then
        log "Would back up existing appearance configs to $backup_dir"
        return 0
    fi
    mkdir -p "$backup_dir"
    local rel
    for rel in \
        .config/alacritty/alacritty.toml \
        .config/gtk-3.0/gtk.css \
        .config/xfce4/helpers.rc \
        .config/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml \
        .config/xfce4/xfconf/xfce-perchannel-xml/xfwm4.xml \
        .config/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml \
        .config/xfce4/xfconf/xfce-perchannel-xml/xfce4-desktop.xml \
        .config/plank \
        .config/autostart/Plank.desktop \
        .config/autostart/xfce4-panel.desktop \
        .local/share/xfce4/helpers/alacritty.desktop; do
        if [[ -e "$HOME/$rel" ]]; then
            mkdir -p "$backup_dir/$(dirname "$rel")"
            cp -a "$HOME/$rel" "$backup_dir/$rel"
        fi
    done
    if command -v gsettings >/dev/null 2>&1; then
        gsettings list-recursively "net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/" \
            >"$backup_dir/plank-gsettings.txt" 2>/dev/null || true
    fi
    printf '%s\n' "$backup_dir" >"$HOME/.local/state/minios-customization/last-backup"
    log "Backed up existing appearance configs to $backup_dir"
}

install_theme_fonts_wallpaper_css() {
    log "Installing Nordic-darker theme"
    local theme_dest="$HOME/.local/share/themes/Nordic-darker"
    if (( DRY_RUN )); then
        run mkdir -p "$(dirname "$theme_dest")"
        run rm -rf "$theme_dest"
        run cp -a "$ASSETS_DIR/themes/Nordic-darker" "$theme_dest"
    else
        mkdir -p "$(dirname "$theme_dest")"
        rm -rf "$theme_dest"
        cp -a "$ASSETS_DIR/themes/Nordic-darker" "$theme_dest"
    fi

    log "Installing JetBrains Mono and Inter fonts"
    local font_dest="$HOME/.local/share/fonts/JetBrainsMono-2.304"
    local inter_dest="$HOME/.local/share/fonts/Inter"
    if (( DRY_RUN )); then
        run mkdir -p "$(dirname "$font_dest")"
        run rm -rf "$font_dest"
        run cp -a "$ASSETS_DIR/fonts/JetBrainsMono-2.304" "$font_dest"
        run mkdir -p "$(dirname "$inter_dest")"
        run rm -rf "$inter_dest"
        run cp -a "$ASSETS_DIR/fonts/Inter" "$inter_dest"
        run fc-cache -f
    else
        mkdir -p "$(dirname "$font_dest")"
        rm -rf "$font_dest"
        cp -a "$ASSETS_DIR/fonts/JetBrainsMono-2.304" "$font_dest"
        mkdir -p "$(dirname "$inter_dest")"
        rm -rf "$inter_dest"
        cp -a "$ASSETS_DIR/fonts/Inter" "$inter_dest"
        fc-cache -f >/dev/null 2>&1 || fc-cache -f
    fi

    PICTURES_DIR="$(xdg-user-dir PICTURES 2>/dev/null || true)"
    if [[ -z ${PICTURES_DIR:-} || "$PICTURES_DIR" == "$HOME" ]]; then
        PICTURES_DIR="$HOME/Pictures"
    fi
    WALLPAPER_DEST="$PICTURES_DIR/Wallpapers/nord_valley.png"
    log "Installing wallpaper: $WALLPAPER_DEST"
    if (( DRY_RUN )); then
        run mkdir -p "$(dirname "$WALLPAPER_DEST")"
        run cp -a "$ASSETS_DIR/wallpapers/nord_valley.png" "$WALLPAPER_DEST"
    else
        mkdir -p "$(dirname "$WALLPAPER_DEST")"
        cp -a "$ASSETS_DIR/wallpapers/nord_valley.png" "$WALLPAPER_DEST"
    fi

    log "Installing GTK panel stylesheet"
    if (( DRY_RUN )); then
        run mkdir -p "$HOME/.config/gtk-3.0"
        run cp -a "$CONFIG_DIR/gtk-3.0/gtk.css" "$HOME/.config/gtk-3.0/gtk.css"
    else
        mkdir -p "$HOME/.config/gtk-3.0"
        cp -a "$CONFIG_DIR/gtk-3.0/gtk.css" "$HOME/.config/gtk-3.0/gtk.css"
    fi
}

configure_alacritty_terminal() {
    log "Installing Alacritty Nord theme and setting it as default XFCE terminal"
    if (( DRY_RUN )); then
        run mkdir -p "$HOME/.config/alacritty"
        run cp -a "$CONFIG_DIR/alacritty/alacritty.toml" "$HOME/.config/alacritty/alacritty.toml"
        run mkdir -p "$HOME/.local/share/xfce4/helpers"
        run cp -a "$CONFIG_DIR/xfce4/helpers/alacritty.desktop" "$HOME/.local/share/xfce4/helpers/alacritty.desktop"
        echo "+ set TerminalEmulator=alacritty in $HOME/.config/xfce4/helpers.rc"
    else
        mkdir -p "$HOME/.config/alacritty"
        cp -a "$CONFIG_DIR/alacritty/alacritty.toml" "$HOME/.config/alacritty/alacritty.toml"
        mkdir -p "$HOME/.local/share/xfce4/helpers"
        cp -a "$CONFIG_DIR/xfce4/helpers/alacritty.desktop" "$HOME/.local/share/xfce4/helpers/alacritty.desktop"

        local helpers="$HOME/.config/xfce4/helpers.rc"
        mkdir -p "$(dirname "$helpers")"
        if [[ -f "$helpers" ]]; then
            if grep -q '^TerminalEmulator=' "$helpers"; then
                sed -i 's/^TerminalEmulator=.*/TerminalEmulator=alacritty/' "$helpers"
            else
                if [[ -s "$helpers" && -n "$(tail -c 1 "$helpers")" ]]; then
                    printf '\n' >>"$helpers"
                fi
                printf 'TerminalEmulator=alacritty\n' >>"$helpers"
            fi
        else
            printf 'TerminalEmulator=alacritty\n' >"$helpers"
        fi
    fi

    # On Debian-style systems also point x-terminal-emulator at Alacritty when
    # it is registered as an alternative.
    if command -v update-alternatives >/dev/null 2>&1 && command -v alacritty >/dev/null 2>&1; then
        local alacritty_bin
        alacritty_bin="$(command -v alacritty)"
        if update-alternatives --list x-terminal-emulator 2>/dev/null | grep -qx "$alacritty_bin"; then
            if (( DRY_RUN )); then
                printf '+ sudo update-alternatives --set x-terminal-emulator %q\n' "$alacritty_bin"
            else
                sudo update-alternatives --set x-terminal-emulator "$alacritty_bin" >/dev/null 2>&1 || \
                    warn "could not set x-terminal-emulator alternative to $alacritty_bin"
            fi
        fi
    fi
}

apply_xfce_settings() {
    if ! command -v xfconf-query >/dev/null 2>&1; then
        warn "xfconf-query not found; skipping XFCE settings import"
        return 0
    fi

    log "Applying xsettings, xfwm4, and xfce4-panel settings"
    if (( DRY_RUN )); then
        printf '+ xfce4-panel --quit\n'
    elif (( ! NO_RESTART )); then
        xfce4-panel --quit >/dev/null 2>&1 || true
        sleep 0.5
    fi

    local extra=()
    (( DRY_RUN )) && extra+=(--dry-run)
    python3 "$SCRIPT_DIR/xfconf_import.py" "${extra[@]}" \
        "$CONFIG_DIR/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml"
    python3 "$SCRIPT_DIR/xfconf_import.py" "${extra[@]}" \
        "$CONFIG_DIR/xfce4/xfconf/xfce-perchannel-xml/xfwm4.xml"
    python3 "$SCRIPT_DIR/xfconf_import.py" "${extra[@]}" \
        "$CONFIG_DIR/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml"

    # Desktop appearance: hide desktop icons, use the Nord wallpaper on every
    # known monitor/workspace, and add entries for currently connected outputs.
    log "Applying wallpaper and desktop icon settings"
    run xfconf-query -c xfce4-desktop -p /desktop-icons/style -n -t int -s 0
    run xfconf-query -c xfce4-desktop -p /desktop-icons/file-icons/show-home -n -t bool -s true
    run xfconf-query -c xfce4-desktop -p /desktop-icons/file-icons/show-trash -n -t bool -s true
    run xfconf-query -c xfce4-desktop -p /desktop-icons/file-icons/show-filesystem -n -t bool -s false
    run xfconf-query -c xfce4-desktop -p /desktop-icons/file-icons/show-removable -n -t bool -s false
    run xfconf-query -c xfce4-desktop -p /desktop-menu/show -n -t bool -s false

    local prop
    while IFS= read -r prop; do
        case "$prop" in
            */last-image) run xfconf-query -c xfce4-desktop -p "$prop" -s "$WALLPAPER_DEST" ;;
            */image-style) run xfconf-query -c xfce4-desktop -p "$prop" -s 5 ;;
        esac
    done < <(xfconf-query -c xfce4-desktop -l 2>/dev/null | grep -E '^/backdrop/.*/(last-image|image-style)$' || true)

    if command -v xrandr >/dev/null 2>&1 && [[ -n ${DISPLAY:-} ]]; then
        local output workspace base
        while IFS= read -r output; do
            [[ -z $output ]] && continue
            for workspace in 0 1 2 3; do
                base="/backdrop/screen0/monitor${output}/workspace${workspace}"
                if ! xfconf-query -c xfce4-desktop -p "$base/last-image" >/dev/null 2>&1; then
                    run xfconf-query -c xfce4-desktop -p "$base/last-image" -n -t string -s "$WALLPAPER_DEST"
                    run xfconf-query -c xfce4-desktop -p "$base/image-style" -n -t int -s 5
                fi
            done
        done < <(xrandr --listmonitors 2>/dev/null | awk 'NR>1 {print $2}' | sed 's/^[+*]*//')
    fi
}

restart_xfce_components() {
    if (( NO_RESTART )); then
        log "Skipping XFCE/WM/panel restart (--no-restart)"
        return 0
    fi
    if (( DRY_RUN )); then
        log "Would restart xfsettingsd, xfwm4, xfce4-panel, xfdesktop"
        return 0
    fi
    if [[ -z ${DISPLAY:-} ]]; then
        warn "DISPLAY is not set; XFCE components will pick up settings on next login"
        return 0
    fi

    log "Restarting XFCE components"
    if command -v xfsettingsd >/dev/null 2>&1; then
        (setsid xfsettingsd --replace >/dev/null 2>&1 </dev/null &) || true
    fi
    if command -v xfwm4 >/dev/null 2>&1; then
        (setsid xfwm4 --replace >/dev/null 2>&1 </dev/null &) || true
        sleep 2
        # An exiting older xfwm4 can briefly write back its cached layout;
        # re-assert the few saved appearance keys once the new WM is settled.
        if command -v xfconf-query >/dev/null 2>&1; then
            xfconf-query -c xfwm4 -p /general/theme -s "Nordic-darker" >/dev/null 2>&1 || true
            xfconf-query -c xfwm4 -p /general/button_layout -s "|HMC" >/dev/null 2>&1 || true
            xfconf-query -c xfwm4 -p /general/title_font -s "Inter Bold 9" >/dev/null 2>&1 || true
        fi
    fi
    if pgrep -x xfce4-panel >/dev/null 2>&1; then
        xfce4-panel --restart >/dev/null 2>&1 || true
    elif command -v xfce4-panel >/dev/null 2>&1; then
        (setsid xfce4-panel -d >/dev/null 2>&1 </dev/null &) || true
    fi
    if command -v xfdesktop >/dev/null 2>&1; then
        xfdesktop --reload >/dev/null 2>&1 || true
    fi
    sleep 0.5
}

configure_plank() {
    log "Configuring Plank dock"
    local dock_dir="$HOME/.config/plank/dock1/launchers"
    local restart_plank=0
    if (( ! NO_RESTART && ! DRY_RUN )) && [[ -n ${DISPLAY:-} ]] && command -v plank >/dev/null 2>&1; then
        pkill -x plank >/dev/null 2>&1 || true
        sleep 0.5
        restart_plank=1
    fi
    if (( DRY_RUN )); then
        run mkdir -p "$dock_dir"
        run rm -f "$dock_dir"/*.dockitem
    else
        mkdir -p "$dock_dir"
        rm -f "$dock_dir"/*.dockitem
    fi

    local items=()
    local template base launcher_url desktop_name resolved appdir
    # Keep the reference dock order: VLC, Files, Mousepad, Chrome, Firefox, OBS.
    local dock_order=(
        vlc-1.dockitem
        thunar.dockitem
        org.xfce.mousepad.dockitem
        com.google.Chrome-1.dockitem
        firefox-esr.dockitem
        com.obsproject.Studio.dockitem
    )
    for base in "${dock_order[@]}"; do
        template="$CONFIG_DIR/plank/dock1/launchers/$base"
        [[ -e "$template" ]] || continue
        launcher_url="$(sed -n 's/^Launcher=//p' "$template")"
        desktop_name="$(basename "${launcher_url#file://}")"
        resolved=""
        for appdir in /usr/share/applications "$HOME/.local/share/applications"; do
            if [[ -f "$appdir/$desktop_name" ]]; then
                resolved="$appdir/$desktop_name"
                break
            fi
        done
        if [[ -z $resolved ]]; then
            warn "Skipping dock item $base: $desktop_name is not installed"
            continue
        fi
        if (( DRY_RUN )); then
            log "Would install launcher $base -> file://$resolved"
        else
            printf '[PlankDockItemPreferences]\nLauncher=file://%s\n' "$resolved" >"$dock_dir/$base"
        fi
        items+=("$base")
    done

    if ! command -v gsettings >/dev/null 2>&1; then
        warn "gsettings not found; Plank dock settings not applied"
        return 0
    fi

    local schema_path="net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/"
    run gsettings set "$schema_path" alignment "center"
    run gsettings set "$schema_path" items-alignment "center"
    run gsettings set "$schema_path" icon-size 48
    run gsettings set "$schema_path" position "bottom"
    run gsettings set "$schema_path" hide-mode "intelligent"
    run gsettings set "$schema_path" theme "Transparent"
    run gsettings set "$schema_path" zoom-enabled false
    run gsettings set "$schema_path" tooltips-enabled true

    local array_value="[" i
    for i in "${!items[@]}"; do
        [[ $i -gt 0 ]] && array_value+=", "
        array_value+="'${items[$i]}'"
    done
    array_value+="]"
    run gsettings set "$schema_path" dock-items "$array_value"

    log "Installing autostart entries"
    if (( DRY_RUN )); then
        run mkdir -p "$HOME/.config/autostart"
        run cp -a "$CONFIG_DIR/autostart/Plank.desktop" "$HOME/.config/autostart/Plank.desktop"
        if [[ -f "$CONFIG_DIR/autostart/xfce4-panel.desktop" ]]; then
            run cp -a "$CONFIG_DIR/autostart/xfce4-panel.desktop" "$HOME/.config/autostart/xfce4-panel.desktop"
        fi
    else
        mkdir -p "$HOME/.config/autostart"
        cp -a "$CONFIG_DIR/autostart/Plank.desktop" "$HOME/.config/autostart/Plank.desktop"
        if [[ -f "$CONFIG_DIR/autostart/xfce4-panel.desktop" ]]; then
            cp -a "$CONFIG_DIR/autostart/xfce4-panel.desktop" "$HOME/.config/autostart/xfce4-panel.desktop"
        fi
    fi

    if (( NO_RESTART )); then
        log "Skipping Plank restart (--no-restart)"
        return 0
    fi
    if (( DRY_RUN )); then
        log "Would restart Plank"
        return 0
    fi
    if [[ -z ${DISPLAY:-} ]]; then
        warn "DISPLAY is not set; Plank will start on next login"
        return 0
    fi
    if (( restart_plank )) && command -v plank >/dev/null 2>&1; then
        (setsid plank >/dev/null 2>&1 </dev/null &) || true
        sleep 0.5
    fi
}

log "XFCE customization from $REPO_ROOT"
if (( DRY_RUN )); then
    log "Dry run: no changes will be made"
fi

ensure_dependencies || warn "continuing with existing packages; missing packages may limit the look"
if (( INSTALL_DOCK_APPS )); then
    install_dock_apps
fi

backup_existing
install_theme_fonts_wallpaper_css
configure_alacritty_terminal
apply_xfce_settings
restart_xfce_components
configure_plank

log "Done"
if (( ! DRY_RUN )); then
    if [[ -x "$SCRIPT_DIR/verify.sh" ]]; then
        log "Running verification"
        bash "$SCRIPT_DIR/verify.sh" || {
            warn "verification reported problems; see output above"
            exit 1
        }
    fi
    if [[ -f "$HOME/.local/state/minios-customization/last-backup" ]]; then
        log "Backup saved at: $(cat "$HOME/.local/state/minios-customization/last-backup")"
    fi
    log "If anything still looks old, log out and back in once."
fi

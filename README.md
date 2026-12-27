# MiniOS / XFCE Customization

Saved XFCE desktop appearance (reference: MiniOS 6 / Debian 13) and an
OpenCode agent that can reproduce it on any Linux XFCE desktop, including a
fresh MiniOS installation.

![Reference MiniOS desktop](docs/reference.png)

_Reference look on MiniOS 6 (1920x1080)._

Reference look:

- **GTK / XFWM theme:** [Nordic-darker](https://github.com/EliverLara/Nordic)
  (bundled under `assets/themes/Nordic-darker`, GPLv3 license included)
- **Icon theme:** Papirus-Dark (`papirus-icon-theme`)
- **Cursor:** Breeze_Light, 24px (`breeze-cursor-theme`)
- **Fonts:** JetBrains Mono 2.304 and Inter (both bundled, SIL OFL), global
  `JetBrains Mono 9`, panel clocks `JetBrains Mono 10`, window titles
  `Inter Bold 9`
- **Terminal:** Alacritty with the Nord color theme (`assets/...` config) set
  as the default XFCE terminal
- **Wallpaper:** `nord_valley.png` 3840x2160, zoomed on all workspaces;
  desktop icons hidden
- **Top panel:** single 24px full-width black XFCE panel with Whisker menu,
  pager, date/time clocks, XKB layout, notification bell, screenshot, volume,
  power status, system tray, and shutdown action. The default panels are
  removed.
- **Bottom dock:** Plank with the `Transparent` theme, 48px centered icons at
  the bottom, auto-started. Pinned order: VLC, Thunar, Mousepad, Chrome,
  Firefox, OBS Studio.
- **Panel CSS:** `~/.config/gtk-3.0/gtk.css` paints the panel deep black and
  adds spacing before the tray.

## Quick start (any XFCE desktop)

```bash
git clone https://github.com/z81980440/minios-customization.git ~/minios-customization
cd ~/minios-customization
./scripts/apply.sh
./scripts/verify.sh
```

The target can be MiniOS or any other Linux XFCE desktop (Debian/Ubuntu,
Fedora, Arch, openSUSE, Alpine, etc.). The bundled theme, fonts, wallpaper,
and configs work locally; missing dependencies (Papirus-Dark, Plank,
Breeze_Light cursor, Alacritty) are installed best-effort with the detected
package manager (`apt-get`, `dnf`, `yum`, `pacman`, `zypper`, or `apk`). If a
package is unavailable, install it manually and re-run or use
`--no-packages`.

Then log out and back in once if the panel or dock ever need a fresh session.
Existing appearance files are backed up under
`~/.local/state/minios-customization/backups/`.

On a fresh MiniOS the optional dock apps (VLC, OBS Studio, Google Chrome) may
not be installed. `apply.sh` skips missing launchers and keeps the reference
order for the apps that exist. To install all of them:

```bash
./scripts/apply.sh --install-dock-apps
```

`--install-dock-apps` installs VLC and OBS Studio with the package manager and
downloads Google Chrome from Google's official `.deb` URL on apt/dnf systems.
Ask before running it if the user has not requested those apps.

### Using the OpenCode agent

Install OpenCode first if it is not already available:

```bash
curl -fsSL https://opencode.ai/install | bash
```

The repository includes a project agent at
`.opencode/agents/minios-customizer.md`. In OpenCode started inside this repo,
select the `minios-customizer` agent (it is available as both primary and
subagent) and ask it to apply the customization, for example:

> Apply this repo's XFCE desktop customization to this desktop.

You can also ask the normal Build agent to use the `minios-customizer`
subagent, or run it non-interactively from the repo directory:

```bash
opencode run --agent minios-customizer "Apply this repo's XFCE desktop customization."
```

The agent runs the two scripts above, reports any skipped optional dock apps,
and verifies the result.

## Scripts

```text
scripts/
  apply.sh             Idempotent installer for the whole look (any XFCE desktop)
  xfconf_import.py     Replays xfconf per-channel XML into the live xfconf daemon
  verify.sh            Checks files, terminal, xfconf values, panel, wallpaper, Plank
```

`apply.sh` options:

| Option | Meaning |
| --- | --- |
| `--dry-run` | Print every action without modifying the system |
| `--no-packages` | Do not install missing system packages (alias: `--no-apt`) |
| `--no-restart` | Write configs without restarting XFCE/Plank |
| `--install-dock-apps` | Also install VLC, OBS Studio, and Google Chrome |
| `-h`, `--help` | Show help |

Requirements: a Linux XFCE desktop session (X11) with `xfconf-query`,
`xfce4-panel`, `xfwm4`, `xfdesktop`, `gsettings`, and `python3`; sudo is used
only for system package installation when dependencies are missing. The script
does not read or copy credentials, SSH keys, browser profiles, or OpenCode
auth/service files.

## Repository layout

```text
.opencode/agents/minios-customizer.md   OpenCode agent
assets/
  fonts/Inter/                          Inter fonts + OFL
  fonts/JetBrainsMono-2.304/            Full JetBrains Mono fonts + OFL
  themes/Nordic-darker/                 Complete Nordic-darker GTK/XFWM theme
  wallpapers/nord_valley.png            Wallpaper
docs/reference.png                     Reference screenshot
config/
  alacritty/alacritty.toml              Alacritty Nord color theme
  autostart/Plank.desktop               Start Plank in XFCE
  autostart/xfce4-panel.desktop         XFCE panel autostart entry
  gtk-3.0/gtk.css                       Deep-black panel overrides
  plank/dock1/launchers/*.dockitem      Pinned dock items
  xfce4/helpers.rc                      Default terminal setting reference
  xfce4/helpers/alacritty.desktop       Alacritty XFCE terminal helper
  xfce4/xfconf/xfce-perchannel-xml/
    xsettings.xml                       Theme, icons, cursor, fonts
    xfwm4.xml                           Window manager appearance
    xfce4-panel.xml                     Black top panel definition
scripts/
  apply.sh
  xfconf_import.py
  verify.sh
```

## What `apply.sh` changes

1. Installs missing dependencies with the available package manager:
   Papirus-Dark icon theme, Plank, Breeze_Light cursor, and Alacritty.
2. Copies the bundled theme, JetBrains Mono and Inter fonts, wallpaper, and
   `gtk.css`.
3. Installs the Alacritty Nord config and sets `TerminalEmulator=alacritty` in
   `~/.config/xfce4/helpers.rc` (and sets `x-terminal-emulator` on
   Debian-style systems when registered).
4. Re-imports the saved `xsettings`, `xfwm4`, and `xfce4-panel` xfconf channels
   (replacing existing XFCE panels with the single top panel).
5. Sets the desktop wallpaper on every known monitor/workspace and for the
   currently connected outputs, hides desktop icons, and reloads `xfdesktop`.
6. Configures Plank's dock settings and launcher order, installs its autostart
   entry, and starts it.
7. Restarts `xfsettingsd`, `xfwm4`, `xfce4-panel`, and `xfdesktop` and runs
   `verify.sh`.

## Restore

Every run creates a timestamped backup of the replaced appearance files; the
latest path is stored in `~/.local/state/minios-customization/last-backup`.
Copy the files from that backup directory back to their relative locations
under `$HOME` and reload/restart the desktop to roll back.

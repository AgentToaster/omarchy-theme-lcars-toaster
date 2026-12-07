# Omarchy LCARS Toaster

An Omarchy LCARS desktop using the palette, desktop overrides, and live top,
left, and bottom frame from
[Drache93/omarchy-lcars](https://github.com/Drache93/omarchy-lcars), with only
the screensaver from
[Blackhydra78/omarchy-lcars-theme](https://github.com/Blackhydra78/omarchy-lcars-theme).

## Install

Clone the repository, then from its root install the local theme link, frame
plugin, and theme-switch hook:

```bash
mkdir -p ~/src
git clone https://github.com/AgentToaster/omarchy-theme-lcars-toaster.git ~/src/omarchy-theme-lcars-toaster
cd ~/src/omarchy-theme-lcars-toaster
mkdir -p ~/.config/omarchy/themes ~/.config/omarchy/plugins ~/.config/omarchy/hooks/theme-set.d ~/.local/bin ~/.local/share/fonts/antonio
mkdir -p ~/.local/state/omarchy
touch ~/.local/state/omarchy/lcars-toaster-red-alert.json
ln -s "$PWD" ~/.config/omarchy/themes/lcars-toaster
ln -s "$PWD/red-alert-theme" ~/.config/omarchy/themes/lcars-toaster-red-alert
cp -a plugin/lcars.frame ~/.config/omarchy/plugins/
install -m 755 hooks/theme-set.d/50-lcars-toaster-frame ~/.config/omarchy/hooks/theme-set.d/
install -m 755 bin/lcars-sounds ~/.local/bin/lcars-sounds
curl -fsSL 'https://github.com/google/fonts/raw/main/ofl/antonio/Antonio%5Bwght%5D.ttf' -o ~/.local/share/fonts/antonio/Antonio.ttf
fc-cache -f ~/.local/share/fonts/antonio
omarchy-shell shell rescanPlugins
omarchy plugin enable lcars.frame
omarchy theme set lcars-toaster
~/.config/omarchy/themes/lcars-toaster/screensaver/install.sh
```

Log out and back in for the screensaver launcher override to enter the session
path. It plays while LCARS Toaster or its Red Alert palette is active and falls
back to Omarchy's screensaver for other themes. To remove the override, run:

```bash
~/.config/omarchy/themes/lcars-toaster/screensaver/install.sh uninstall
```

The screensaver needs `mpv`, `socat`, and `jq`; regenerating its video also
needs Chromium and `ffmpeg`. The theme includes no wallpaper assets; Omarchy
generates a background from the palette.

## Frame controls

The top-band `POWER` button opens Omarchy's system menu; `BAT` opens the
default battery/power panel, while volume and network open their standard
panels, each anchored to its LCARS button. The date block opens the default
calendar, anchored to that block. These panels are theme-local adaptations of
Omarchy's MIT-licensed shell panels. The coffee-cup icon beside the bottom-right
clock toggles Omarchy's stay-awake mode and highlights while idle locking is
paused. `VPN` opens an installed WireGuard plugin and is red when disconnected
or blue when connected.
`COPILOT` opens an installed GitHub Copilot plugin and sits just left of the
stardate. The plugin IDs are discovered locally by display name, so
user-specific IDs are not included here.

The bottom-left shield graphic switches to a red-and-white palette, selects
the laptop's workspace 01 and a new empty workspace on each external display,
and covers blocked app areas with a centered transparent red-alert shield and
white status text. Pressing it again invokes Omarchy's lock screen; the previous
per-display workspaces are restored only after the session is unlocked. No show
audio is included or played.

## Contents and attribution

- `colors.toml`, `hyprland.lua`, `foot.ini`, and the original frame code are
  from Drache93's LCARS project.
- `plugin/lcars.frame/panels/` contains theme-local adaptations of Omarchy's
  MIT-licensed clock, audio, network, and power panels.
- Only `screensaver/` is from Blackhydra78's project; no wallpapers are copied.
- The Red Alert shield-strength graphic is an original SVG in
  `plugin/lcars.frame/graphics/`.
- The repository has no imported Git history or system-specific configuration.
  The combined MIT notices are in [LICENSE](LICENSE).

Star Trek and LCARS are trademarks of their respective owners. This is an
unofficial fan project and is not affiliated with or endorsed by them.

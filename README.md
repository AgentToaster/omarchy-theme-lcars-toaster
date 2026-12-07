# Omarchy LCARS Toaster

An Omarchy theme combining the LCARS palette and desktop overrides from
[Drache93/omarchy-lcars](https://github.com/Drache93/omarchy-lcars) with the
screensaver and wallpapers from
[Blackhydra78/omarchy-lcars-theme](https://github.com/Blackhydra78/omarchy-lcars-theme).

## Install

Omarchy derives a theme slug from a repository name differently than this
repository's requested name, so install it as a local theme symlink:

```bash
git clone https://github.com/AgentToaster/omarchy-theme-lcars-toaster.git ~/src/omarchy-theme-lcars-toaster
ln -s ~/src/omarchy-theme-lcars-toaster ~/.config/omarchy/themes/lcars-toaster
omarchy theme set lcars-toaster
~/.config/omarchy/themes/lcars-toaster/screensaver/install.sh
```

Log out and back in for the screensaver launcher override to enter the session
path. It plays only while `lcars-toaster` is active and falls back to Omarchy's
screensaver for other themes. To remove the override, run:

```bash
~/.config/omarchy/themes/lcars-toaster/screensaver/install.sh uninstall
```

The screensaver needs `mpv`, `socat`, and `jq`; regenerating its video also
needs Chromium and `ffmpeg`.

## Contents and attribution

- `colors.toml` is adapted from Drache93's LCARS theme; `hyprland.lua` and
  `foot.ini` are its desktop and terminal overrides.
- `backgrounds/` and `screensaver/` are from Blackhydra78's LCARS theme.
- The repository has no imported Git history or system-specific configuration.
  The combined MIT notices are in [LICENSE](LICENSE).

Star Trek and LCARS are trademarks of their respective owners. This is an
unofficial fan project and is not affiliated with or endorsed by them.

# Funtik Glass Music

Dark cosmic theme (deep navy-teal palette derived from Lumon) with a thin
neon rim everywhere — accent cooling into the foreground — instead of thick
colored frames: 1px window border plus a soft accent glow inside the frame,
and the same lit edge on every shell card.

## Contents

- `colors.toml` — palette (Lumon-derived) plus the neon Hyprland border
  (`hyprland_active_border`: accent -> foreground at 45deg) and the dim
  inactive border (`hyprland_inactive_border`).
- `backgrounds/` — 4 wallpapers from the author's collection:
  wolf under a nebula sky (default), Milky Way, earth and moon, dark cube.
- `shell.*.toml` — section overrides merged into the generated shell.toml
  at apply time: every shell surface border (popups, notifications, menu,
  launcher, polkit, lock, tooltip) becomes the accent -> foreground neon
  gradient at 55% alpha, 1px wide. These survive git-clone installs.
- `hyprland.lua` — 1px neon window rim + inner accent glow + soft neutral
  shadow + rounding 8, plus persistent workspaces 6–8 so eight workspace
  bubbles show in the bar. **Dropped by `omarchy theme install` from git repos**
  (Omarchy strips *.lua from cloned themes). Full fidelity install:
  copy this whole folder to `~/.config/omarchy/themes/funtik-glass-music/` by
  hand (scp/rsync/tarball), then `omarchy theme set "Funtik Glass Music"`.
  Via git clone the look still lands except the window glow/width/shadow
  fall back to defaults (the border keeps the neon accent gradient from
  colors.toml).

## Folio plugin payload

`folio-plugin-foldersize/` — user plugin for the Folio file manager adding
a «Размер» context action (recursive folder/file size via `du -sh`, shown
as a Folio notice). Install manually:

```bash
mkdir -p ~/.local/share/folio/plugins
cp -r folio-plugin-foldersize ~/.local/share/folio/plugins/foldersize
chmod +x ~/.local/share/folio/plugins/foldersize/size
```

(The `funtik-glass` transfer tarball's `install.sh` does this for you.)

## Not part of the theme

The matching desktop mods (glass dock/bar with floating cards, big dock
icons with charge indicators, workspace bubbles) live in separate
user plugins (`funtik.*` in `~/.config/omarchy/plugins/`) and config
snippets; they are not theme files and must be copied and selected
separately (`omarchy bar use`, shell.json plugin ids). A tarball with
those payloads may be distributed next to this theme.

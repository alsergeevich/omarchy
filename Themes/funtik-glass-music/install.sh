#!/bin/bash
# Funtik Glass Music installer for Omarchy (Funtik Glass + music visualizer bar).
# Copies the theme + funtik.* plugins, merges shell.json keys, appends the
# Hyprland looknfeel snippet, then applies the theme. Backups are made of
# everything it replaces (suffix .bak-funtik-<timestamp>).
set -uo pipefail

PKG_DIR="$(cd "$(dirname "$0")" && pwd)"
TARGET_HOME="${FUNTIK_INSTALL_HOME:-$HOME}"
TS="$(date +%Y%m%d-%H%M%S)"
THEME_SRC="$PKG_DIR/funtik-glass-music"
PLUGINS_SRC="$PKG_DIR/plugins"
KEYS="$PKG_DIR/shell-keys.json"
SNIPPET="$PKG_DIR/looknfeel-snippet.lua"

CFG="$TARGET_HOME/.config/omarchy"
THEMES="$CFG/themes"
PLUGINS_DST="$CFG/plugins"
SHELL_JSON="$CFG/shell.json"
LOOKNFEEL="$TARGET_HOME/.config/hypr/looknfeel.lua"
LIVE=0
[[ "$TARGET_HOME" == "$HOME" ]] && LIVE=1

say() { echo "[funtik-glass-music] $*"; }
warn() { echo "[funtik-glass-music] WARN: $*" >&2; }

[[ -d $THEME_SRC ]] || { echo "theme folder not found next to install.sh" >&2; exit 1; }
[[ -f $KEYS ]] || { echo "shell-keys.json not found next to install.sh" >&2; exit 1; }

mkdir -p "$THEMES" "$PLUGINS_DST" "$(dirname "$LOOKNFEEL")"

# --- theme -----------------------------------------------------------------
if [[ -e $THEMES/funtik-glass-music ]]; then
  mv "$THEMES/funtik-glass-music" "$THEMES/funtik-glass-music.bak-funtik-$TS"
  say "backed up existing theme to funtik-glass-music.bak-funtik-$TS"
fi
cp -r "$THEME_SRC" "$THEMES/funtik-glass-music"
say "theme installed: $THEMES/funtik-glass-music"

# --- cava (music visualizer backend) ---------------------------------------
if ! command -v cava >/dev/null 2>&1 && [[ ! -x "$TARGET_HOME/.local/bin/cava" ]]; then
  warn "cava not found in PATH: the music visualizer needs it (e.g. sudo pacman -S cava)."
  warn "The theme and bar still install; the visualizer stays silent until cava is available."
fi

# --- plugins ---------------------------------------------------------------
if [[ -d $PLUGINS_SRC ]]; then
  for d in "$PLUGINS_SRC"/funtik.*; do
    [[ -d $d ]] || continue
    name="$(basename "$d")"
    if [[ -e $PLUGINS_DST/$name ]]; then
      mv "$PLUGINS_DST/$name" "$PLUGINS_DST/$name.bak-funtik-$TS"
    fi
    cp -r "$d" "$PLUGINS_DST/$name"
    say "plugin installed: $name"
  done
fi

# --- Folio plugin: folder/file size action -----------------------------------
FOLIO_PLUGIN_SRC="$PKG_DIR/folio-plugins/foldersize"
if [[ -d $FOLIO_PLUGIN_SRC ]]; then
  FOLIO_PLUGINS_DST="$TARGET_HOME/.local/share/folio/plugins"
  mkdir -p "$FOLIO_PLUGINS_DST"
  if [[ -e $FOLIO_PLUGINS_DST/foldersize ]]; then
    mv "$FOLIO_PLUGINS_DST/foldersize" "$FOLIO_PLUGINS_DST/foldersize.bak-funtik-$TS"
  fi
  cp -r "$FOLIO_PLUGIN_SRC" "$FOLIO_PLUGINS_DST/foldersize"
  chmod +x "$FOLIO_PLUGINS_DST/foldersize/size"
  say "folio plugin installed: foldersize (Размер)"
fi

# --- shell.json merge ------------------------------------------------------
cp "$SHELL_JSON" "$SHELL_JSON.bak-funtik-$TS" 2>/dev/null \
  && say "backed up shell.json to shell.json.bak-funtik-$TS" || true

python3 - "$SHELL_JSON" "$KEYS" <<'PY'
import json, pathlib, sys
shell_path, keys_path = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
keys = json.loads(keys_path.read_text())
cfg = {}
if shell_path.exists():
    try:
        cfg = json.loads(shell_path.read_text())
    except Exception:
        cfg = {}
cfg.setdefault("version", 1)

bar_keys = keys.get("bar") or {}
bar = cfg.setdefault("bar", {})
for k in ("id", "background", "position", "layout"):
    if k in bar_keys and bar_keys[k] is not None:
        bar[k] = bar_keys[k]

if keys.get("dock") is not None:
    cfg["dock"] = keys["dock"]

def union_ids(existing, additions):
    out = list(existing or [])
    have = {e.get("id") for e in out if isinstance(e, dict)}
    for e in additions or []:
        if isinstance(e, dict) and e.get("id") not in have:
            out.append(e)
            have.add(e.get("id"))
        elif isinstance(e, str) and e not in have:
            out.append(e)
            have.add(e)
    return out

cfg["plugins"] = union_ids(cfg.get("plugins"), keys.get("plugins"))
merged_disabled = list(dict.fromkeys(list(cfg.get("disabledPlugins") or []) + list(keys.get("disabledPlugins") or [])))
if merged_disabled:
    cfg["disabledPlugins"] = merged_disabled

shell_path.parent.mkdir(parents=True, exist_ok=True)
shell_path.write_text(json.dumps(cfg, ensure_ascii=False, indent=2) + "\n")
print("[funtik-glass-music] shell.json merged")
PY

# --- Hyprland looknfeel snippet --------------------------------------------
touch "$LOOKNFEEL"
if grep -q "Funtik Glass" "$LOOKNFEEL"; then
  say "looknfeel.lua already contains the Funtik Glass snippet, skipping"
else
  cat "$SNIPPET" >> "$LOOKNFEEL"
  say "appended Hyprland snippet to looknfeel.lua"
fi

if (( LIVE )); then
  hyprctl reload >/dev/null 2>&1 || warn "hyprctl reload failed; run it manually"
  if [[ -n "$(hyprctl configerrors 2>/dev/null)" ]]; then
    warn "Hyprland config errors after reload:"
    hyprctl configerrors 2>/dev/null || true
  fi
  omarchy restart shell >/dev/null 2>&1 || warn "shell restart failed; run: omarchy restart shell"
  say "applying theme (terminal/shell may restart — this is expected)..."
  omarchy theme set "Funtik Glass Music" \
    || warn "theme set did not finish cleanly; run manually: omarchy theme set \"Funtik Glass Music\""
else
  say "test mode (FUNTIK_INSTALL_HOME=$TARGET_HOME): skipping hyprctl/shell/theme commands"
fi

say "done. Backups carry the suffix .bak-funtik-$TS next to the originals."

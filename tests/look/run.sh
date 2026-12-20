#!/usr/bin/env bash
# Author: 0xWulf (dev@0xwulf.dev)
# Description: Render every Oppacrypt panel state & bar symbol sheet offscreen in
#              matte-black and catppuccin-latte (+40% long strings) without touching the desktop.
# Date modified: 2026-12-20
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
OUT_DIR="${1:-$SCRIPT_DIR/out}"
mkdir -p "$OUT_DIR"

OMARCHY_SHELL="/usr/share/omarchy/shell"
OMARCHY_THEMES="/usr/share/omarchy/themes"

render_theme() {
  local theme="$1"
  local long_strings="$2"

  local work
  work="$(mktemp -d /tmp/oppacrypt-look.XXXXXX)"
  trap 'rm -rf "$work"' RETURN

  mkdir -p "$work/home/.local/state/omarchy/current" "$work/home/.config" "$work/shell" "$work/run"
  chmod 0700 "$work/run"
  cp -a "$OMARCHY_THEMES/$theme" "$work/home/.local/state/omarchy/current/theme"

  for entry in "$OMARCHY_SHELL"/*; do
    local base
    base="$(basename "$entry")"
    [[ "$base" == "shell.qml" ]] && continue
    ln -s "$entry" "$work/shell/$base"
  done
  cp "$SCRIPT_DIR/render.qml" "$work/shell/shell.qml"

  if [[ "$long_strings" == "1" ]]; then
    cp -a "$PLUGIN_ROOT" "$work/shell/oppacrypt"
    rm -rf "$work/shell/oppacrypt/.git"
    python3 - "$work/shell/oppacrypt/i18n/en.json" <<'PY'
import json, sys
p = sys.argv[1]
with open(p, "r", encoding="utf-8") as f:
    data = json.load(f)

def stretch(s: str) -> str:
    # Add ~40% realistic German-length padding without breaking %1 placeholders.
    extra = " (Erweiterte Ansicht)"
    if len(s) <= 8:
        return s + " (Lang)"
    pad_len = max(4, int(len(s) * 0.4))
    pad = " — Verschlüsselungssystem"[:pad_len]
    return s + pad

out = {}
for k, v in data.items():
    if isinstance(v, str):
        out[k] = stretch(v)
    elif isinstance(v, dict):
        out[k] = {ck: stretch(cv) for ck, cv in v.items()}
    else:
        out[k] = v
with open(p, "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, indent=2)
PY
  else
    ln -s "$PLUGIN_ROOT" "$work/shell/oppacrypt"
  fi

  echo "=== Rendering theme=$theme long=$long_strings ==="
  env -u WAYLAND_DISPLAY \
    HOME="$work/home" \
    XDG_RUNTIME_DIR="$work/run" \
    LOOK_OUT_DIR="$OUT_DIR" \
    LOOK_THEME="$theme" \
    LOOK_LONG_STRINGS="$long_strings" \
    QT_QPA_PLATFORM=offscreen \
    QT_QUICK_BACKEND=software \
    quickshell -p "$work/shell/shell.qml"

  if [[ "$long_strings" != "1" && -f "$OUT_DIR/${theme}-bar-symbols.png" ]]; then
    magick "$OUT_DIR/${theme}-bar-symbols.png" -filter Point -resize 800% "$OUT_DIR/${theme}-bar-symbols-8x.png"
    echo "Enlarged 8x: $OUT_DIR/${theme}-bar-symbols-8x.png"
  fi
}

render_theme "matte-black" "0"
render_theme "catppuccin-latte" "0"
render_theme "matte-black" "1"

echo "=== Contrast check ==="
python3 "$SCRIPT_DIR/contrast-check.py"

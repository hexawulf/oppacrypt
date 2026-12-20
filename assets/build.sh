#!/usr/bin/env bash
# Author: 0xWulf (dev@0xwulf.dev)
# Description: Build metadata-free PNG assets (512, 128, social-preview) from the Oppacrypt avatar.
# Date modified: 2026-12-20
set -euo pipefail

SRC="${1:?usage: assets/build.sh /path/to/oppacrypt.png}"
OUT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ ! -f "$SRC" ]]; then
  echo "error: source image not found: $SRC" >&2
  exit 1
fi

if command -v magick >/dev/null 2>&1; then
  IM=(magick)
elif command -v convert >/dev/null 2>&1; then
  IM=(convert)
else
  echo "error: ImageMagick (magick or convert) is required" >&2
  exit 1
fi

# 1. oppacrypt-512.png: Lanczos downscale, transparent, all metadata stripped, <= 250 KB.
"${IM[@]}" "$SRC" \
  -auto-orient -orient Undefined \
  -filter Lanczos -resize 512x512 \
  -strip -define png:exclude-chunk=all \
  -define png:compression-level=9 \
  "$OUT_DIR/oppacrypt-512.png"

# 2. oppacrypt-128.png: Lanczos downscale, transparent, all metadata stripped, <= 30 KB.
"${IM[@]}" "$SRC" \
  -auto-orient -orient Undefined \
  -filter Lanczos -resize 128x128 \
  -strip -define png:exclude-chunk=all \
  -define png:compression-level=9 \
  "$OUT_DIR/oppacrypt-128.png"

# 3. social-preview.png: 1280x640, avatar + "Oppacrypt" + "Encrypted vaults for Omarchy"
#    on the avatar's own dark teal (#062629), <= 1 MB.
FONT_BOLD="$(fc-match -f '%{file}' 'sans-serif:bold' 2>/dev/null || true)"
FONT_REG="$(fc-match -f '%{file}' 'sans-serif:regular' 2>/dev/null || true)"
[[ -n "$FONT_BOLD" && -f "$FONT_BOLD" ]] || { echo "error: could not resolve bold sans-serif font" >&2; exit 1; }
[[ -n "$FONT_REG" && -f "$FONT_REG" ]] || { echo "error: could not resolve regular sans-serif font" >&2; exit 1; }

"${IM[@]}" -size 1280x640 xc:'#062629' \
  \( "$SRC" -filter Lanczos -resize 420x420 \) -gravity West -geometry +110+0 -composite \
  -gravity West \
  -fill '#E6FAFA' -font "$FONT_BOLD" -pointsize 88 -annotate +590-55 'Oppacrypt' \
  -fill '#7CE0DD' -font "$FONT_REG" -pointsize 38 -annotate +594+42 'Encrypted vaults for Omarchy' \
  -fill '#008F8B' -draw 'rectangle 594,398 1110,402' \
  -fill '#9BC8C7' -font "$FONT_REG" -pointsize 24 -annotate +594+118 'VeraCrypt-compatible · polkit · oppacrypt-cli' \
  -strip -define png:exclude-chunk=all \
  -define png:compression-level=9 \
  "$OUT_DIR/social-preview.png"

# Verify size budgets.
check_size() {
  local f="$1" max="$2" sz
  sz="$(stat -c '%s' "$f")"
  if (( sz > max )); then
    echo "error: $f is ${sz} bytes, exceeds limit ${max}" >&2
    exit 1
  fi
  echo "OK: $(basename "$f") = ${sz} bytes (limit ${max})"
}

check_size "$OUT_DIR/oppacrypt-512.png" 256000
check_size "$OUT_DIR/oppacrypt-128.png" 30720
check_size "$OUT_DIR/social-preview.png" 1048576

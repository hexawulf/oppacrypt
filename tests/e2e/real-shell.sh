#!/usr/bin/env bash
# Author: 0xWulf (dev@0xwulf.dev)
# Description: Runs the complete Omarchy shell in a sandbox (bwrap: private home, no system bus, no
#              network, no root) under headless sway, adds this plugin with the real "omarchy plugin
#              add", reloads the plugins, restarts the shell, and checks each time that the bar widget
#              answers. Needs an Omarchy host, so CI does not run it. Run it before every release.
# Date modified: 2026-12-20
# Usage: tests/e2e/real-shell.sh [plugin-dir] [out-dir]
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
src="$(realpath "${1:-$root}")"
if [[ -n "${2:-}" ]]; then
  mkdir -p "$2"
  x="$(mktemp -d "$(realpath "$2")/run.XXXXXX")"
else
  x="$(mktemp -d /tmp/oppacrypt-shell.XXXXXX)"
  trap 'rm -rf "$x"' EXIT
fi
mkdir -p "$x"/{home,out,src}; cp -a "$src"/. "$x/src/"; rm -rf "$x/src/.git"
git -C "$x/src" init -q -b main; git -C "$x/src" add -A; git -C "$x/src" -c commit.gpgsign=false -c user.name=t -c user.email=t@example.invalid commit -q -m t
cat > "$x/out/in.sh" <<'I'
#!/bin/bash
export PATH=/usr/bin:/usr/sbin OMARCHY_PATH=/usr/share/omarchy; L=/run/out/log
start() { quickshell -n -p /usr/share/omarchy/shell --no-color > $L.$1 2>&1 & q=$!
  for i in $(seq 100); do omarchy-shell shell ping >/dev/null 2>&1 && break; omarchy plugin list --json 2>/dev/null | grep -q omarchy.bar && break; kill -0 $q || break; sleep 0.2; done; }
state() { for i in $(seq 50); do omarchy-shell hexawulf.oppacrypt open >/dev/null 2>&1 && { echo "$1: widget answers"; sleep 1; grim /run/out/$1.png; omarchy-shell hexawulf.oppacrypt close >/dev/null 2>&1; return; }; sleep 0.2; done; echo "$1: NO WIDGET"; grim /run/out/$1.png; }
{ start add; omarchy plugin add file:///run/src --enable --yes 2>&1 | tail -2; state add
  omarchy-shell shell reloadPlugins; sleep 1; state reload
  kill $q; wait $q; start restart; state restart; kill $q; } > /run/out/result 2>&1
swaymsg exit
I
printf 'output * bg #333333 solid_color\noutput HEADLESS-1 resolution 1600x900\nxwayland disable\nexec bash /run/out/in.sh\n' > "$x/out/sway.conf"
mkdir -p "$x/home/.config/omarchy/plugins" "$x/home/.local/state/omarchy/current"; cp -a /usr/share/omarchy/themes/matte-black "$x/home/.local/state/omarchy/current/theme"
bwrap --unshare-all --die-with-parent --ro-bind / / --dev /dev --proc /proc --tmpfs /tmp --tmpfs /run --tmpfs /home --bind "$x/home" /home/t \
  --bind "$x/out" /run/out --ro-bind "$x/src" /run/src --dir /run/rt --chmod 0700 /run/rt --clearenv --setenv PATH /usr/bin:/usr/sbin --setenv HOME /home/t --setenv USER t \
  --setenv LANG C.UTF-8 --setenv XDG_RUNTIME_DIR /run/rt --setenv OMARCHY_PATH /usr/share/omarchy --setenv QT_QPA_PLATFORM wayland --setenv QT_QUICK_BACKEND software \
  --setenv WLR_BACKENDS headless --setenv WLR_RENDERER pixman --setenv WLR_LIBINPUT_NO_DEVICES 1 --setenv GIT_CONFIG_COUNT 1 --setenv GIT_CONFIG_KEY_0 safe.directory --setenv GIT_CONFIG_VALUE_0 '*' \
  timeout 110 dbus-run-session sway -c /run/out/sway.conf > "$x/out/sway.log" 2>&1 || true
cat "$x/out/result" || true
grep -hE 'Plugin widget|is not a type' "$x"/out/log.* | sort | uniq -c | cut -c1-220 || true
if [[ "$(grep -c ': widget answers$' "$x/out/result")" == 3 ]]; then
  echo "PASS: the bar widget loads after adding, reloading and restarting"
else
  echo "FAIL: the bar widget did not load every time" >&2
  exit 1
fi

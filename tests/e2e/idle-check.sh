#!/usr/bin/env bash
# Author: 0xWulf (dev@0xwulf.dev)
# Description: Measure idle Service.qml in real Quickshell for 60s (0 timers, 0 child processes).
# Date modified: 2026-12-20
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IDLE_SEC="${IDLE_SEC:-60}"
IDLE_MS=$(( IDLE_SEC * 1000 ))

WORK="$(mktemp -d /tmp/oppacrypt-idle.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/home/.config" "$WORK/cfg" "$WORK/run"
chmod 0700 "$WORK/run"

PLUGIN_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ln -s "$PLUGIN_ROOT/Service.qml" "$WORK/cfg/Service.qml"
ln -s "$PLUGIN_ROOT/lib" "$WORK/cfg/lib"
cp "$SCRIPT_DIR/idle_harness.qml" "$WORK/cfg/shell.qml"

echo "=== Starting ${IDLE_SEC}s idle measurement of Service.qml (panelOpen=false) ==="
env -u WAYLAND_DISPLAY \
  HOME="$WORK/home" \
  XDG_RUNTIME_DIR="$WORK/run" \
  IDLE_MS="$IDLE_MS" \
  QT_QPA_PLATFORM=offscreen \
  QT_QUICK_BACKEND=software \
  quickshell -p "$WORK/cfg/shell.qml" >"$WORK/qs.log" 2>&1 &
QS_PID=$!

max_children=0
samples=0
while kill -0 "$QS_PID" 2>/dev/null; do
  # Count all direct child processes of quickshell via /proc/<pid>/task/*/children
  c=0
  for cf in "/proc/$QS_PID"/task/*/children; do
    if [[ -r "$cf" ]]; then
      for _kid in $(cat "$cf" 2>/dev/null || true); do
        c=$(( c + 1 ))
      done
    fi
  done
  if (( c > max_children )); then
    max_children=$c
  fi
  samples=$(( samples + 1 ))
  sleep 0.5
done

wait "$QS_PID"
rc=$?
cat "$WORK/qs.log"
echo "IDLE_PROC_CHECK samples=$samples maxChildProcesses=$max_children exitCode=$rc"
if (( rc != 0 || max_children != 0 )); then
  echo "FAIL: idle measurement saw non-zero exit or child processes" >&2
  exit 1
fi
echo "PASS: 0 service timers and 0 child processes over ${IDLE_SEC}s"

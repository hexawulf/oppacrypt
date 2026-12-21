#!/usr/bin/env bash
# Author: 0xWulf (dev@0xwulf.dev)
# Description: Run real Quickshell Service E2E against oppacrypt-cli 0.6.2 + canary scan.
# Date modified: 2026-12-22
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLI_BIN="${OPPACRYPT_CLI_BIN:?set OPPACRYPT_CLI_BIN to compiled oppacrypt-cli 0.6.2}"
VAULT_DIR="${E2E_VAULT_DIR:?set E2E_VAULT_DIR to throwaway vaults directory}"
E2E_UID="$(id -u)"
REAL_HOME="$HOME"

WORK="$(mktemp -d /tmp/oppacrypt-e2e.XXXXXX)"
SANDBOX_HOME="$WORK/home"
ARTIFACTS="$WORK/artifacts"
CFG="$WORK/cfg"
RUN_RT="$WORK/run"
mkdir -p "$SANDBOX_HOME/.config/oppacrypt" "$ARTIFACTS" "$CFG" "$RUN_RT"
chmod 0700 "$RUN_RT"

PLUGIN_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ln -s "$PLUGIN_ROOT/Service.qml" "$CFG/Service.qml"
ln -s "$PLUGIN_ROOT/CryptomatorBackend.qml" "$CFG/CryptomatorBackend.qml"
ln -s "$PLUGIN_ROOT/Job.qml" "$CFG/Job.qml"
ln -s "$PLUGIN_ROOT/FileSizeProbe.qml" "$CFG/FileSizeProbe.qml"
ln -s "$PLUGIN_ROOT/BoundedFileReader.qml" "$CFG/BoundedFileReader.qml"
ln -s "$PLUGIN_ROOT/FilePicker.qml" "$CFG/FilePicker.qml"
ln -s "$PLUGIN_ROOT/lib" "$CFG/lib"
cp "$SCRIPT_DIR/e2e_harness.qml" "$CFG/shell.qml"

VAULT_NAME="octest-plugin-e2e"
VAULT_PATH="${VAULT_DIR}/${VAULT_NAME}.vc"
MOUNTPOINT="${REAL_HOME}/Oppacrypt/${VAULT_NAME}"
POLICY_FILE="$WORK/fake.policy"
CANARY_PW="${E2E_PASSWORD:-octest-canary-9f3c7e1a-secret}"
# The launcher records its environment, so the password must not be in ours.
unset E2E_PASSWORD

cleanup() {
  rm -f "$VAULT_PATH"
  rmdir "${REAL_HOME}/Oppacrypt" 2>/dev/null || true
  rm -rf "$WORK"
}
trap cleanup EXIT

rm -f "$VAULT_PATH"
"$CLI_BIN" polkit-policy >"$POLICY_FILE"
printf '%s\n' "$CANARY_PW" >"$WORK/canary.txt"
chmod 0600 "$WORK/canary.txt"

export OPPACRYPT_CLI_BIN="$CLI_BIN"
export E2E_LAUNCHER="$SCRIPT_DIR/test-launcher.sh"
export E2E_VAULT_PATH="$VAULT_PATH"
export E2E_VAULT_NAME="$VAULT_NAME"
export E2E_CONFIG_PATH="$SANDBOX_HOME/.config/oppacrypt/vaults.json"
export E2E_POLICY_PATH="$POLICY_FILE"
export E2E_CANARY_FILE="$WORK/canary.txt"
export E2E_UID="$E2E_UID"
export E2E_MOUNTPOINT="$MOUNTPOINT"
export E2E_STATE_SNAP="$ARTIFACTS/run-state.json"
export E2E_TRACE_LOG="$ARTIFACTS/launcher-trace.log"

echo "=== Running Quickshell Service.qml E2E ==="
env -u WAYLAND_DISPLAY \
  HOME="$SANDBOX_HOME" \
  XDG_RUNTIME_DIR="$RUN_RT" \
  QT_QPA_PLATFORM=offscreen \
  QT_QUICK_BACKEND=software \
  quickshell -p "$CFG/shell.qml" >"$ARTIFACTS/quickshell.log" 2>&1 || {
    cat "$ARTIFACTS/quickshell.log" >&2
    exit 1
  }
cat "$ARTIFACTS/quickshell.log"

cp "$E2E_CONFIG_PATH" "$ARTIFACTS/vaults.json"
echo "=== vaults.json written by Service.qml ==="
stat -c '%a %n' "$E2E_CONFIG_PATH"
cat "$ARTIFACTS/vaults.json"
[ "$(stat -c '%a' "$E2E_CONFIG_PATH")" = "600" ]

echo "=== /run/oppacrypt state captured while open ==="
cat "$ARTIFACTS/run-state.json"

"$SCRIPT_DIR/canary-scan.sh" "$ARTIFACTS" "$CANARY_PW"

#!/usr/bin/env bash
# Author: 0xWulf (dev@0xwulf.dev)
# Description: Scan E2E artifacts for canary password leaks, with positive control.
# Date modified: 2026-12-20
set -euo pipefail

SCAN_DIR="${1:?usage: canary-scan.sh <artifact-dir> <canary-password>}"
CANARY="${2:?usage: canary-scan.sh <artifact-dir> <canary-password>}"

echo "=== Canary scan on $SCAN_DIR ==="
ls -la "$SCAN_DIR"

if grep -rn -F "$CANARY" "$SCAN_DIR"; then
  echo "FAIL: canary password leaked in $SCAN_DIR!" >&2
  exit 1
fi
echo "PASS: 0 occurrences of canary password in all E2E artifacts (argv, env, logs, vaults.json, /run/oppacrypt state)"

# Positive control: plant the canary in a temp copy and verify the exact same scan catches it.
ctrl_dir="$(mktemp -d /tmp/oppacrypt-canary-ctrl.XXXXXX)"
trap 'rm -rf "$ctrl_dir"' EXIT
cp -a "$SCAN_DIR/." "$ctrl_dir/"
printf 'planted-leak=%s\n' "$CANARY" >>"$ctrl_dir/planted.log"

if grep -rn -F "$CANARY" "$ctrl_dir" >/dev/null; then
  echo "PASS: positive control detected planted canary in $ctrl_dir/planted.log"
else
  echo "FAIL: positive control did NOT detect planted canary!" >&2
  exit 1
fi

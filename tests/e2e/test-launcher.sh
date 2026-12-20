#!/usr/bin/env bash
# Author: 0xWulf (dev@0xwulf.dev)
# Description: Test-only privileged launcher substituting for pkexec in E2E tests.
#              Never referenced by shipped plugin code.
# Date modified: 2026-12-20
set -euo pipefail

if [[ -n "${E2E_TRACE_LOG:-}" ]]; then
  {
    echo "=== LAUNCH $(date -u +%Y-%m-%dT%H:%M:%SZ) ==="
    printf 'ARGV:'
    for a in "$@"; do printf ' [%s]' "$a"; done
    printf '\n'
    echo "ENV:"
    env | sort
  } >>"$E2E_TRACE_LOG"
fi

# Safety guard: only operate on octest-* vaults/names.
ok_target=0
for a in "$@"; do
  case "$(basename "$a")" in
    octest-*) ok_target=1 ;;
  esac
done
if [[ "$ok_target" -ne 1 ]]; then
  echo "test-launcher: refusing non-octest target: $*" >&2
  exit 1
fi

UID_NOW="$(id -u)"
if [[ -n "${E2E_SUDO_LOG:-}" ]]; then
  printf 'sudo -n env -i PATH=/usr/bin PKEXEC_UID=%s' "$UID_NOW" >>"$E2E_SUDO_LOG"
  for a in "$@"; do printf ' %s' "$a" >>"$E2E_SUDO_LOG"; done
  printf '\n' >>"$E2E_SUDO_LOG"
fi

# pkexec of polkit 128 sets SUDO_UID and SUDO_GID next to PKEXEC_UID.
exec sudo -n env -i PATH=/usr/bin "PKEXEC_UID=${UID_NOW}" "SUDO_UID=${UID_NOW}" "SUDO_GID=$(id -g)" "$@"

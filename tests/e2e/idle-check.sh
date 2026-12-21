#!/usr/bin/env bash
# Author: 0xWulf (dev@0xwulf.dev)
# Description: Service.qml in real Quickshell with the panel closed: nothing runs for 60 s
#              after the start, and vaults opened or closed elsewhere are noticed. No root needed.
# Date modified: 2026-12-22
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IDLE_SEC="${IDLE_SEC:-60}"

WORK="$(mktemp -d /tmp/oppacrypt-idle.XXXXXX)"
QS_PID=""
cleanup() {
  if [[ -n "$QS_PID" ]]; then kill "$QS_PID" 2>/dev/null || true; fi
  rm -rf "$WORK"
}
trap cleanup EXIT
mkdir -p "$WORK/home/.config" "$WORK/cfg" "$WORK/rt" "$WORK/run"
chmod 0700 "$WORK/rt"

PLUGIN_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ln -s "$PLUGIN_ROOT/Service.qml" "$WORK/cfg/Service.qml"
ln -s "$PLUGIN_ROOT/CryptomatorBackend.qml" "$WORK/cfg/CryptomatorBackend.qml"
ln -s "$PLUGIN_ROOT/Job.qml" "$WORK/cfg/Job.qml"
ln -s "$PLUGIN_ROOT/FileSizeProbe.qml" "$WORK/cfg/FileSizeProbe.qml"
ln -s "$PLUGIN_ROOT/BoundedFileReader.qml" "$WORK/cfg/BoundedFileReader.qml"
ln -s "$PLUGIN_ROOT/FilePicker.qml" "$WORK/cfg/FilePicker.qml"
ln -s "$PLUGIN_ROOT/lib" "$WORK/cfg/lib"
cp "$SCRIPT_DIR/idle_harness.qml" "$WORK/cfg/shell.qml"
echo '{"version":1,"vaults":[]}' >"$WORK/home/.config/vaults.json"
echo '<action id="dev.0xwulf.oppacrypt.open"/>' >"$WORK/policy"

# Stands in for the CLI: logs each call and reports one open vault per state file.
cat >"$WORK/cli" <<'CLI'
#!/usr/bin/env bash
echo "$1" >>"$IDLE_CALLS"
if [[ "$1" == version ]]; then echo "oppacrypt-cli 0.6.2"; exit; fi
sep=""
printf '{"schema":1,"version":"0.6.2","open":['
for f in "$IDLE_RUN_DIR"/oppacrypt/*.json; do
  [[ -e "$f" ]] || continue
  n="$(basename "$f" .json)"
  printf '%s{"name":"%s","vault":"/v/%s.vc","mountpoint":"/m/%s","mapping":"oppacrypt-%s","fs":"exfat","read_only":false,"uid":1000}' "$sep" "$n" "$n" "$n" "$n"
  sep=","
done
echo '],"vaults":[]}'
CLI
chmod +x "$WORK/cli"
: >"$WORK/calls"

env -u WAYLAND_DISPLAY \
  HOME="$WORK/home" \
  XDG_RUNTIME_DIR="$WORK/rt" \
  IDLE_MS="$(( IDLE_SEC * 1000 ))" \
  IDLE_POSITIVE_CONTROL="${IDLE_POSITIVE_CONTROL:-0}" \
  IDLE_CLI="$WORK/cli" IDLE_POLICY="$WORK/policy" IDLE_CONFIG="$WORK/home/.config/vaults.json" \
  IDLE_CM_BIN="/nonexistent-cryptomator" \
  IDLE_RUN_DIR="$WORK/run" IDLE_CALLS="$WORK/calls" \
  QT_QPA_PLATFORM=offscreen \
  QT_QUICK_BACKEND=software \
  quickshell -p "$WORK/cfg/shell.qml" >"$WORK/qs.log" 2>&1 &
QS_PID=$!

fail() { cat "$WORK/qs.log" "$WORK/calls"; echo "FAIL: $*" >&2; exit 1; }

# wait_log TEXT SECONDS: until the log ends up containing TEXT.
wait_log() {
  local i
  for (( i = 0; i < $2 * 10; i++ )); do
    if grep -q "$1" "$WORK/qs.log"; then return 0; fi
    kill -0 "$QS_PID" 2>/dev/null || fail "quickshell ended early"
    sleep 0.1
  done
  fail "no '$1' within $2 s"
}

wait_log IDLE_BEGIN 15
calls_before="$(wc -l <"$WORK/calls")"
children=0
samples=0
end=$(( SECONDS + IDLE_SEC ))
while (( SECONDS < end )); do
  for cf in "/proc/$QS_PID"/task/*/children; do
    if [[ -r "$cf" && -n "$(cat "$cf" 2>/dev/null || true)" ]]; then children=$(( children + 1 )); fi
  done
  samples=$(( samples + 1 ))
  sleep 0.5
done
wait_log IDLE_SUMMARY 10
calls_after="$(wc -l <"$WORK/calls")"
echo "startup calls: $(tr '\n' ' ' <"$WORK/calls")"
grep -o 'IDLE_SUMMARY.*' "$WORK/qs.log"
echo "IDLE_PROC_CHECK samples=$samples samplesWithChildren=$children cliCallsWhileIdle=$(( calls_after - calls_before ))"
(( children == 0 && calls_after == calls_before )) || fail "something ran while idle"
if grep -q 'serviceTimers=0' "$WORK/qs.log"; then fail "the check did not find the service's timer"; fi
if grep -q 'serviceTimers=1 ' "$WORK/qs.log"; then fail "the check did not find CryptomatorBackend's timer"; fi
grep -q 'serviceActiveTimers=0' "$WORK/qs.log" || fail "a service timer ran while idle"
echo "PASS: 0 timers, 0 child processes and 0 CLI calls in ${IDLE_SEC} s"

mkdir "$WORK/run/oppacrypt"
echo '{}' >"$WORK/run/oppacrypt/a.json"
wait_log 'OPEN_COUNT 1' 5
echo '{}' >"$WORK/run/oppacrypt/b.json"
wait_log 'OPEN_COUNT 2' 5
rm "$WORK/run/oppacrypt/a.json" "$WORK/run/oppacrypt/b.json"
wait_log 'OPEN_COUNT 0' 5
if grep -E 'WARN|ERROR' "$WORK/qs.log" | grep -v -i 'portal\|dbus'; then fail "quickshell logged a problem"; fi
echo "PASS: vaults opened and closed elsewhere were noticed"

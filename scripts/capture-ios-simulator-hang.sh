#!/usr/bin/env bash
# BoxedVN: collect a sample of the running Simulator app without restarting it.
# GPLv2 or later; see license.txt.
set -euo pipefail
if [[ $(uname -s) != Darwin || $# -gt 1 ]]; then
    printf 'Usage on the Mac: %s [booted iPad Simulator UDID]\n' "$0" >&2
    exit 2
fi
simulator=${1:-booted}
bundle=org.boxedwine.boxedvn.simulator
app=$(xcrun simctl get_app_container "$simulator" "$bundle" app)
data=$(xcrun simctl get_app_container "$simulator" "$bundle" data)
# Match the executable path in the selected Simulator, never the native app or
# other booted Simulator copies. Do not use ps to print unrelated arguments.
exe="$app/BoxedVN"
pid=$(ps -axww -o pid= -o comm= | awk -v path="$exe" -v alternate="${exe#/private}" '
    { pid=$1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "");
      if ($0 == path || $0 == alternate || $0 == "/private" path) print pid }')
if [[ ! "$pid" =~ ^[0-9]+$ ]]; then
    printf 'Could not uniquely identify the running BoxedVN Simulator process.\n' >&2
    exit 1
fi

umask 077
out=$(mktemp -d "${TMPDIR:-/tmp}/boxedvn-hang.XXXXXX")
if ! sample "$pid" 3 10 -file "$out/stack-sample.txt" >&2; then
    printf 'Could not sample PID %s. Capture while the app is still running.\n' "$pid" >&2
fi
# Filenames use a zero-padded local timestamp. Choose only the latest session
# and bound the excerpt so a huge repeating log does not end up in the report.
shopt -s nullglob
logs=("$data"/Documents/Logs/boxedvn-*.log)
count=${#logs[@]}
if (( count > 0 )); then
    tail -c 131072 "${logs[count - 1]}" | tail -n 160 > "$out/boxedvn-session.txt"
fi
if [[ ! -s "$out/stack-sample.txt" && ! -s "$out/boxedvn-session.txt" ]]; then
    rmdir "$out" 2>/dev/null || true
    printf 'No stack or session log was captured.\n' >&2
    exit 1
fi
printf 'Report folder: %s\nReview these files for private paths or filenames before sharing.\n' "$out"

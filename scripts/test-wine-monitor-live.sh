#!/usr/bin/env bash
# Linux dummy SDL fixture for Windows live monitor size in Wine 11. GPLv2+
# Usage: scripts/test-wine-monitor-live.sh BOXEDWIN WINE11_ZIP [new result directory]
set -euo pipefail
host=$(realpath "${1:?path to Linux boxedwin with BOXEDWIN_TEST_INPUT=ON}")
archive=$(realpath "${2:?path to Wine 11 ZIP}")
src=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
run=${3:-$(mktemp -d)}
mkdir -p "$run"
mkdir -p "$run/live/apps" "$run/live/root" "$run/fixed/apps" "$run/fixed/root"
"${MINGW_CC:-i686-w64-mingw32-gcc}" -Wall -O2 "$src/tools/boxedwin/monitor_live.c" \
    -o "$run/live/apps/monitor-live.exe" -luser32
cp "$run/live/apps/monitor-live.exe" "$run/fixed/apps/monitor-live.exe"
"${PYTHON:-python3}" -B "$src/tools/boxedwin/monitor_live.py" "$host" "$archive" "$run" || {
    printf 'Win32 monitor test failed. Logs: %s\n' "$run" >&2
    exit 1
}
printf 'Win32 monitor test passed. Logs: %s\n' "$run"

#!/usr/bin/env bash
# Verify an arbitrary portrait launch resolution reaches the Win32 monitor.
# GPLv2 or later; see license.txt.
# Usage: scripts/test-wine-monitor-size.sh BOXEDWIN WINE11_ZIP
set -euo pipefail
host="$(realpath "${1:?path to Linux boxedwin}")"
archive="$(realpath "${2:?path to Wine 11 ZIP}")"
src="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
run="$(mktemp -d)"
trap 'rm -rf "${run}"' EXIT
mkdir "${run}/apps" "${run}/root"
"${MINGW_CC:-i686-w64-mingw32-gcc}" -Wall -O2 "${src}/tools/boxedwin/monitor_size.c" \
    -o "${run}/apps/monitor.exe" -luser32
export SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy SDL_RENDER_DRIVER=software
if ! timeout -k 5 210 "${host}" -zip "${archive}" -root "${run}/root" \
    -resolution 960x1372 -mount_drive "${run}/apps" d \
    -env 'WINEDLLOVERRIDES=mscoree,mshtml=' /bin/wine 'D:\monitor.exe' \
    >"${run}/wine.log" 2>&1; then
    cat "${run}/wine.log" >&2
    exit 1
fi
tr -d '\r' < "${run}/apps/monitor-size.txt" | grep -Fx '960x1372 monitor=960x1372 work=960x1372'

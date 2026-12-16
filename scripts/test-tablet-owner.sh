#!/usr/bin/env bash
# Isolated PE32 test: no SAI, no X server. BOXEDWIN_TEST_INPUT Linux interpreter required.
# Usage: scripts/test-tablet-owner.sh build/boxedwin TinyCore15Wine11.0.zip
set -euo pipefail
host=$(realpath "${1:?path to boxedwin}")
archive=$(realpath "${2:?path to Wine 11 zip}")
cd "$(dirname "$0")/.."
python=${PYTHON:-python3}
"$python" -c 'from PIL import Image'
cc=${MINGW_CC:-i686-w64-mingw32-gcc}
run=$(mktemp -d)
printf 'Test results in %s\n' "$run"
mkdir "$run/root"
bash scripts/build-tablet.sh "$run/apps"
"$cc" -Wall -O2 -static-libgcc -Iinclude -Itools/boxedwin tools/boxedwin/tablet_owner.c -o "$run/apps/owner.exe"
export SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy SDL_RENDER_DRIVER=software
unset BOXEDWIN_PEN_MOUSE BOXEDWIN_TEST_DIR
timeout -k 5 300 "$host" -zip "$archive" -root "$run/root" -mount_drive "$run/apps" d \
    -env 'WINEDLLOVERRIDES=wintab32=n;mscoree,mshtml=' /bin/wine 'D:\probe.exe' >"$run/probe.log" 2>&1
grep -q '^PASS' "$run/apps/pen.csv"
grep -Fx 'BOXEDWIN_GUEST_EXIT status=0' "$run/probe.log"
grep -Fx 'Boxedwine shutdown' "$run/probe.log"
timeout -k 5 210 "$python" -B tools/boxedwin/tablet_owner.py "$host" "$archive" "$run" lifetime
# Keep the normal-window evidence separate from the queued-stroke case.
mv "$run/apps/owner.log" "$run/apps/owner-lifetime.log"
mv "$run/host.log" "$run/host-lifetime.log"
timeout -k 5 210 "$python" -B tools/boxedwin/tablet_owner.py "$host" "$archive" "$run" backlog

#!/usr/bin/env bash
# Linux host built with BOXEDVN_INTERPRETER=ON and BOXEDWIN_TEST_INPUT=ON.
# Usage: scripts/test-boxedwin.sh build/boxedwin TinyCore15Wine11.0.zip [strokes]
# Requires GNU as/ld, C++17, i686-w64-mingw32-gcc (or MINGW_CC), Python 3
# (or PYTHON) with Pillow. No X server, SAI binary or license is used. By default draw
# 100 mouse and 100 alternating-pressure WinTab strokes on separate canvases.
# Inspect mouse.png, pressure.png and apps/saved.txt under the printed path.
set -euo pipefail
host=$(realpath "${1:?path to boxedwin}")
archive=$(realpath "${2:?path to Wine 11 zip}")
cd "$(dirname "$0")/.."
python=${PYTHON:-python3}
if ! "$python" -c 'from PIL import Image' 2>/dev/null; then
    echo 'The GUI regression requires Python 3 with Pillow. Set PYTHON to that interpreter.' >&2
    exit 2
fi
run=$(mktemp -d)
echo "Test results in $run"
mkdir "$run/root"
cc=${MINGW_CC:-i686-w64-mingw32-gcc}
export SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy SDL_RENDER_DRIVER=software
unset BOXEDWIN_PEN_MOUSE BOXEDWIN_TEST_DIR
as --32 tools/boxedwin/ia32.S -o "$run/test.o"
ld -m elf_i386 "$run/test.o" -o "$run/root/test"
"${CXX:-c++}" -std=c++17 -pthread -Iinclude tools/boxedwin/queue.cpp -o "$run/queue"
"$run/queue"
timeout -k 3 60 "$host" -root "$run/root" -nozip /test >"$run/cpu.log" 2>&1
grep -F 'NormalCPU (IA-32 interpreter)' "$run/cpu.log"
grep -Fx 'IA32 PASS' "$run/cpu.log"
timeout -k 3 60 "$host" -root "$run/root" -zip "$archive" /bin/wine --version >"$run/wine.log" 2>&1
grep -Fx wine-11.0 "$run/wine.log"
bash scripts/build-tablet.sh "$run/apps"
"$cc" -Wall -O2 -msse2 -static-libgcc -Iinclude tools/boxedwin/draw.c "$run/apps/libwt.a" -lgdi32 -o "$run/apps/draw.exe"
timeout -k 3 300 "$host" -root "$run/root" -zip "$archive" -mount_drive "$run/apps" d \
    -env 'WINEDLLOVERRIDES=wintab32=n;mscoree,mshtml=' /bin/wine 'D:\probe.exe' >"$run/probe.log" 2>&1
test "$(wc -l < "$run/apps/pen.csv")" -eq 514
grep -q '^PASS' "$run/apps/pen.csv"
grep -Fx 'BOXEDWIN_GUEST_EXIT status=0' "$run/probe.log"
grep -Fx 'Boxedwine shutdown' "$run/probe.log"
echo 'WinTab 512 PASS'
"$python" -B tools/boxedwin/gui.py "$host" "$archive" "$run" "${3:-100}"

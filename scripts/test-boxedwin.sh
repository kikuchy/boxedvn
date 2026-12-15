#!/usr/bin/env bash
# Linux host built with BOXEDVN_INTERPRETER=ON and BOXEDWIN_TEST_INPUT=ON.
# Usage: scripts/test-boxedwin.sh build/boxedwin TinyCore15Wine11.0.zip [strokes]
set -euo pipefail
host=$(realpath "${1:?path to boxedwin}")
archive=$(realpath "${2:?path to Wine 11 zip}")
cd "$(dirname "$0")/.."
run=$(mktemp -d)
echo "Test results in $run"
mkdir "$run/root"
cc=${MINGW_CC:-i686-w64-mingw32-gcc}
export SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy
unset BOXEDWIN_PEN_MOUSE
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
"$cc" -O2 -msse2 -static-libgcc tools/boxedwin/draw.c -lgdi32 -o "$run/apps/draw.exe"
timeout -k 3 300 "$host" -root "$run/root" -zip "$archive" -mount_drive "$run/apps" d \
    -env WINEDLLOVERRIDES=wintab32=n /bin/wine 'D:\probe.exe' >"$run/probe.log" 2>&1
test "$(wc -l < "$run/apps/pen.csv")" -eq 514
grep -q '^PASS' "$run/apps/pen.csv"
grep -F 'Boxedwine shutdown' "$run/probe.log"
echo 'WinTab 512 PASS'
xvfb-run -a -s '-screen 0 800x600x24 -nolisten tcp' \
    python3 tools/boxedwin/gui.py "$host" "$archive" "$run" "${3:-1}"

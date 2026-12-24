#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/../.."
out=${1:-build/tablet}
mkdir -p "$out"
cc=${MINGW_CC:-i686-w64-mingw32-gcc}
"$cc" -Wall -static-libgcc -O2 -Iinclude -shared tools/boxedwin/wintab.c \
    -Wl,--add-stdcall-alias,--out-implib,"$out/libwt.a" -o "$out/wintab32.dll"
"$cc" -Wall -static-libgcc -O2 -Iinclude tools/boxedwin/probe.c "$out/libwt.a" -o "$out/probe.exe"
"$cc" -Wall -static-libgcc -O2 -Iinclude tools/boxedwin/web-probe.c "$out/libwt.a" -o "$out/web-probe.exe"
"$cc" -DBOXEDWINE_TEST_VIRTUAL_HOVER -Wall -static-libgcc -O2 -Iinclude tools/boxedwin/web-probe.c "$out/libwt.a" -o "$out/web-virtual-probe.exe"

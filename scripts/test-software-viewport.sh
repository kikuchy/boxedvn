#!/usr/bin/env bash
# Headless software viewport and pointer regression; no Wine or proprietary files.
set -euo pipefail
cd "$(dirname "$0")/.."
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
if [[ -n "${SDL2_PREFIX:-}" ]]; then
    sdl=("-I$SDL2_PREFIX/src/include" "-L$SDL2_PREFIX/lib" "-Wl,-rpath,$SDL2_PREFIX/lib" -lSDL2)
else
    read -r -a sdl <<< "$(pkg-config --cflags --libs sdl2)"
fi
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror -Iplatform/sdl \
    tools/boxedwin/software_viewport.cpp -o "$build/test" "${sdl[@]}"
SDL_VIDEODRIVER=dummy "$build/test"

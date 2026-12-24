#!/usr/bin/env bash
set -euo pipefail
[[ $# == 1 ]] || { echo "Usage: $0 /path/to/Boxedwine-26R2-checkout" >&2; exit 64; }
here=$(cd "$(dirname "$0")" && pwd -P)
build=$(cd "$1/project/emscripten/Build/Jit" && pwd -P)
fixture=$(mktemp -d)
pid=''
trap 'if [[ -n "$pid" ]]; then kill "$pid" 2>/dev/null || true; fi; rm -rf -- "$fixture"' EXIT

mkdir -p "$fixture/player" "$fixture/data" "$fixture/root/tmp"
for name in boxedwine.html boxedwine.js boxedwine.wasm boxedwine.css boxedwine-shell.js fsfs.js; do
    test -s "$build/$name"
    if [[ "$name" = boxedwine.html ]]; then target=index.html; else target=$name; fi
    ln -s "$build/$name" "$fixture/player/$target"
done
"${LINUX32_CC:-gcc}" -m32 -ffreestanding -nostdlib -static -fno-pic -fno-pie \
    -Wl,--build-id=none -Os "$here/fixtures/rename-parent-link.c" -o "$fixture/root/tmp/probe"
(cd "$fixture/root" && zip -q "$fixture/data/root.zip" tmp/probe)

port=${BOXEDWINE_TEST_PORT:-8873}
python3 -u -m http.server "$port" --bind 127.0.0.1 --directory "$fixture" >"$fixture/server.log" 2>&1 &
pid=$!
for i in $(seq 1 40); do
    grep -q 'Serving HTTP on 127.0.0.1' "$fixture/server.log" && break
    kill -0 "$pid" 2>/dev/null || { cat "$fixture/server.log" >&2; exit 1; }
    sleep .1
done
grep -q 'Serving HTTP on 127.0.0.1' "$fixture/server.log"
BOXEDWINE_TEST_PLAYER="http://127.0.0.1:$port/player/index.html" node "$here/fixtures/test-rename.cjs"

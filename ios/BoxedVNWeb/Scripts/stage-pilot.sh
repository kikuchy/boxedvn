#!/bin/bash
set -euo pipefail
project="$(cd "$(dirname "$0")/.." && pwd)"
source_dir="${1:?usage: $0 pilot-assets BoxedWine-Build/Jit}"
engine_dir="${2:?pass the patched BoxedWine Build/Jit directory}"
destination="$project/App/Web"
for name in boxedwine.js boxedwine.wasm; do
  test -s "$engine_dir/$name"
done
for name in boxedwine-shell.js boxedwine.css fsfs.js pilot.html; do
  test -s "$source_dir/st-jit/$name"
done
for name in pilot-wine11.zip sai-trial.zip; do
  test -s "$source_dir/data/$name"
done
test -s "$source_dir/touch.js"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
patch -s -o "$tmp/fsfs.js" "$source_dir/st-jit/fsfs.js" "$project/Scripts/fsfs-native-revision.patch"
mkdir -p "$destination/data" "$destination/st-jit"
# Adapt this app's ST-JIT glue without changing the shared engine binary.
python3 "$project/Scripts/bound-web-jit.py" "$engine_dir/boxedwine.js" "$tmp/bounded.js"
python3 "$project/Scripts/instrument-ink.py" "$tmp/bounded.js" "$tmp/boxedwine.js"
mv "$tmp/boxedwine.js" "$destination/st-jit/boxedwine.js"
cp "$engine_dir/boxedwine.wasm" "$destination/st-jit/boxedwine.wasm"
for name in boxedwine-shell.js boxedwine.css; do
  cp "$source_dir/st-jit/$name" "$destination/st-jit/$name"
done
mv "$tmp/fsfs.js" "$destination/st-jit/fsfs.js"
cp "$source_dir/touch.js" "$destination/touch.js"
for name in pilot-wine11.zip sai-trial.zip; do
  cp -c "$source_dir/data/$name" "$destination/data/$name" 2>/dev/null || cp "$source_dir/data/$name" "$destination/data/$name"
done
python3 - "$source_dir/st-jit/pilot.html" "$destination/st-jit/player.html" <<'PY'
import sys
from pathlib import Path
src, dst = map(Path, sys.argv[1:])
html = src.read_text()
assert '<script src=boxedwine.js async></script>' in html
html = html.replace('<head>', '<head><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1"><link href="fullscreen.css" rel="stylesheet">', 1)
html = html.replace('<script src=boxedwine.js async></script>', '<script src="filename.js"></script><script src="native.js"></script><script src="boxedwine.js" async></script>', 1)
html = html.replace('id=showConsole type=checkbox checked', 'id=showConsole type=checkbox')
dst.write_text(html)
PY
prefix="home/username/.wine/drive_c"
mkdir -p "$tmp/$prefix"
"${MINGW32_CC:-i686-w64-mingw32-gcc}" -Wall -Wextra -Os -s -mwindows "$project/Scripts/viewport.c" -o "$tmp/$prefix/BVNViewport.exe"
"${MINGW32_CC:-i686-w64-mingw32-gcc}" -Wall -Wextra -Os -s -mwindows "$project/Tests/drive.c" -o "$tmp/$prefix/BVNDriveTest.exe"
(cd "$tmp" && zip -q "$tmp/viewport.zip" "$prefix/BVNViewport.exe" "$prefix/BVNDriveTest.exe")
mv "$tmp/viewport.zip" "$destination/data/viewport.zip"

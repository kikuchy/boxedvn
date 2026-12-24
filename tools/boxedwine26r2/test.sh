#!/usr/bin/env bash
set -euo pipefail
[[ $# == 2 ]] || { echo "Usage: $0 /path/to/patched-26R2 /path/to/TinyCore15Wine11.0-web.zip" >&2; exit 64; }
engine=$(cd "$1" && pwd -P)
wine=$(cd "$(dirname "$2")" && pwd -P)/$(basename "$2")
fixture=$(mktemp -d)
pid=''
cleanup() { if [[ -n "$pid" ]]; then kill "$pid" 2>/dev/null || true; fi; rm -rf -- "$fixture"; }
trap cleanup EXIT
python3 - "$wine" <<'PY'
import hashlib, sys
with open(sys.argv[1], 'rb') as f:
    digest = hashlib.file_digest(f, "sha256").hexdigest()
if digest != "68190b470ffc5147927166bb1caa061cfda7b3207d1aa4e94bef0a7401fc1415":
    raise SystemExit("Unexpected 26R2 Wine filesystem checksum: " + digest)
PY
mkdir -p "$fixture/player" "$fixture/data"
ln -s "$wine" "$fixture/data/TinyCore15Wine11.0-web.zip"
build="$engine/project/emscripten/Build/Jit"
for f in boxedwine.html boxedwine.js boxedwine.wasm boxedwine.css boxedwine-shell.js fsfs.js; do
    [[ -s "$build/$f" ]] || { echo "Missing $build/$f; build jit with fixture support." >&2; exit 66; }
    name=$f
    [[ "$f" != boxedwine.html ]] || name=index.html
    ln -s "$build/$f" "$fixture/player/$name"
done
node --test "$engine/project/emscripten/boxedwine-shell.test.cjs"
bash "$engine/tools/boxedwin/build.sh" "$fixture/guest"
python3 - "$fixture" <<'PY'
from pathlib import Path
from zipfile import ZipFile,ZIP_DEFLATED
import sys
root=Path(sys.argv[1])
for label,exe in [("fixture","probe"),("pointer","web-probe"),("virtual","web-virtual-probe")]:
    with ZipFile(root/"data"/f"webpen-{label}.zip","w",ZIP_DEFLATED) as z:
        z.write(root/"guest"/f"{exe}.exe","PROBE.EXE")
        z.write(root/"guest"/"wintab32.dll","wintab32.dll")
PY
port=${BOXEDWINE_TEST_PORT:-8750}
python3 -u -m http.server "$port" --bind 127.0.0.1 --directory "$fixture" >"$fixture/server.log" 2>&1 &
pid=$!
for i in $(seq 1 50); do
    grep -q 'Serving HTTP on 127.0.0.1' "$fixture/server.log" && break
    kill -0 "$pid" 2>/dev/null || { cat "$fixture/server.log" >&2; exit 1; }
    sleep .1
done
grep -q 'Serving HTTP on 127.0.0.1' "$fixture/server.log"
BOXEDWINE_TEST_PLAYER="http://127.0.0.1:$port/player/index.html" node "$engine/tools/boxedwin/test-web-pen.cjs"

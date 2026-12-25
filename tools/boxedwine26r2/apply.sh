#!/usr/bin/env bash
set -euo pipefail
[[ $# == 1 ]] || { echo "Usage: $0 /path/to/Boxedwine-26R2-checkout" >&2; exit 64; }
work=$(cd "$(dirname "$0")" && pwd -P)
fork=$(cd "$work/../.." && pwd -P)
engine=$(cd "$1" && pwd -P)
pinned=531d0ae1e4968150dc808c3f957176c6c78996a6
[[ "$(git -C "$engine" rev-parse HEAD)" == "$pinned" ]] || { echo "Expected 26R2 source commit $pinned" >&2; exit 65; }
if [[ -n "$(git -C "$engine" status --porcelain)" ]]; then
    echo "Use a clean 26R2 checkout; this does not overwrite local changes." >&2
    exit 65
fi
patches=("$work/web-pen.patch" "$work/rename-parent-link.patch")
if [[ "${BOXEDWINE_WEB_INK_PHASES:-0}" == 1 || "${BOXEDWINE_WEB_INK_DETAILS:-0}" == 1 ]]; then
    patches+=("$work/ink-phases.patch")
fi
if [[ "${BOXEDWINE_WEB_INK_DETAILS:-0}" == 1 ]]; then
    patches+=("$work/ink-output.patch" "$work/ink-runslice.patch")
fi
git -C "$engine" apply --check "${patches[@]}"
for name in include/boxedpen.h tools/boxedwin; do
    [[ ! -e "$engine/$name" ]] || { echo "Will not overwrite $name" >&2; exit 65; }
done
git -C "$engine" apply "${patches[@]}"
mkdir -p "$engine/tools/boxedwin"
cp "$fork/include/boxedpen.h" "$engine/include/"
for f in tablet.h patterns.h wintab.c; do cp "$fork/tools/boxedwin/$f" "$engine/tools/boxedwin/"; done
cp "$work/fixtures/"* "$engine/tools/boxedwin/"

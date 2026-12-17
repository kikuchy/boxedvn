#!/usr/bin/env bash
# Headless Wine 11 test for the official Japanese 32-bit July SAI2 archive.
# Usage: scripts/test-sai-new-canvas.sh BOXEDWIN WINE11_ZIP SAI2_32BIT_JA_ZIP native|builtin
set -euo pipefail
host=$(realpath "${1:?path to boxedwin}")
wine=$(realpath "${2:?path to Wine 11 zip}")
sai=$(realpath "${3:?path to official SAI 2 2026-07-02b 32-bit Japanese zip}")
mode=${4:-native}
case "$mode" in native|builtin) ;; *) echo 'Expected native or builtin' >&2; exit 2;; esac
cd "$(dirname "$0")/.."
python=${PYTHON:-python3}
"$python" -c 'from PIL import Image'
expected=cdf50af7740a5a0d7b13b2a9d48b837de9937382f29c99513ab290183d9cb355
if [[ "$(sha256sum < "$sai")" != "$expected  -" ]]; then
    echo 'Unexpected SAI archive; see docs/TESTING_SAI.md' >&2
    exit 2
fi
run=$(mktemp -d)
echo "Private SAI test folder (do not publish): $run"
mkdir "$run/root"
# The official archive includes non-ASCII paths; extract the whole folder.
unzip -q "$sai" -d "$run/apps"
if [[ "$mode" == native ]]; then
    bash scripts/build-tablet.sh "$run/apps"
fi
timeout -k 5 440 "$python" -B tools/boxedwin/sai_new_canvas.py "$host" "$wine" "$run" "$mode"

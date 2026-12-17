#!/usr/bin/env bash
# Opt-in: no downloads, no license certificate, no SAI files in the checkout.
# Usage: scripts/test-sai.sh BOXEDWIN WINE11_ZIP SAI2_32BIT_EN_ZIP [pressure|grid|grid-burst|grid-burst-mouse|close-window]
set -euo pipefail
host=$(realpath "${1:?path to boxedwin}")
wine=$(realpath "${2:?path to Wine 11 zip}")
sai=$(realpath "${3:?path to official SAI 2 2026-07-02b 32-bit English zip}")
mode=${4:-pressure}
case "$mode" in
    pressure|grid|grid-burst|grid-burst-mouse|close-window) ;;
    *) echo "Expected pressure, grid, grid-burst, grid-burst-mouse, or close-window" >&2; exit 2 ;;
esac
cd "$(dirname "$0")/.."
python=${PYTHON:-python3}
if ! "$python" -c 'from PIL import Image' 2>/dev/null; then
    echo 'The SAI regression requires Python 3 with Pillow. Set PYTHON to that interpreter.' >&2
    exit 2
fi
# The window geometry and restricted-mode notice are specific to this preview.
expected=2db5483d66fbbce40eb68ce818714b9245e44b5c0d9c6b7b584cb0e3eac83419
if [[ "$(sha256sum < "$sai")" != "$expected  -" ]]; then
    echo 'Unexpected SAI archive, see docs/TESTING_SAI.md' >&2
    exit 2
fi
run=$(mktemp -d)
echo "Private SAI test folder (do not publish): $run"
mkdir "$run/root"
"$python" -m zipfile -e "$sai" "$run/apps"
bash scripts/build-tablet.sh "$run/apps"
export SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy SDL_RENDER_DRIVER=software
unset BOXEDWIN_PEN_MOUSE BOXEDWIN_TEST_DIR
# Initialize the new prefix and verify the real bridge before launching SAI.
timeout -k 3 300 "$host" -root "$run/root" -zip "$wine" -mount_drive "$run/apps" d \
    -env 'WINEDLLOVERRIDES=wintab32=n;mscoree,mshtml=' /bin/wine 'D:\probe.exe' >"$run/probe.log" 2>&1
grep -q '^PASS' "$run/apps/pen.csv"
grep -Fx 'BOXEDWIN_GUEST_EXIT status=0' "$run/probe.log"
"$python" -B tools/boxedwin/sai.py "$host" "$wine" "$run" "$mode"

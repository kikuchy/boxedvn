#!/usr/bin/env bash
# Stage pinned Wine 11 and one unmodified Japanese font for local use.
# GPLv2; see license.txt.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
source "${BOXEDVN_SCRIPT_DIR}/dependencies.lock.sh"

[[ $# -ge 1 && $# -le 2 ]] || die "Usage: stage-local-runtime.sh DESTINATION [--cached-only]"
[[ $# -eq 1 || $2 == --cached-only ]] || die "Unknown argument: $2"
destination=$1
cache="${BOXEDVN_THIRD_PARTY}/local-runtime"
wine_cache="${BOXEDVN_THIRD_PARTY}/rootfs"
font=NotoSansCJKjp-Regular.otf
wine_pin=""
for entry in "${BOXEDVN_ROOTFS_ENTRIES[@]}"; do
    if [[ ${entry%%|*} == wine11 ]]; then wine_pin=$entry; break; fi
done
[[ -n $wine_pin ]] || die "No pinned Wine 11 root filesystem."
IFS='|' read -r id wine_url wine_sha wine_bytes description <<< "$wine_pin"
if [[ $# -eq 2 ]]; then
    for f in "$wine_cache/wine11.zip" "$cache/$font" "$cache/Noto-OFL.txt"; do
        require_file "$f" "Build once without --skip-dependencies to cache local runtime assets."
    done
    verify_sha256 "$wine_cache/wine11.zip" "$wine_sha"
    verify_sha256 "$cache/$font" "$BOXEDVN_NOTO_CJK_JP_SHA256"
    verify_sha256 "$cache/Noto-OFL.txt" "$BOXEDVN_NOTO_CJK_OFL_SHA256"
else
    "${BOXEDVN_SCRIPT_DIR}/fetch-rootfs.sh" --id wine11 --output-dir "$wine_cache"
    download_pinned "$BOXEDVN_NOTO_CJK_BASE/Sans/OTF/Japanese/$font" \
        "$cache/$font" "$BOXEDVN_NOTO_CJK_JP_SHA256"
    download_pinned "$BOXEDVN_NOTO_CJK_BASE/LICENSE" \
        "$cache/Noto-OFL.txt" "$BOXEDVN_NOTO_CJK_OFL_SHA256"
fi

mkdir -p "$destination/Fonts"
# Keep a locally prepared SAI compatibility build across ordinary rebuilds.
# Nothing is downloaded or injected automatically on a fresh checkout.
module="${BOXEDVN_WINE11_LOCAL_NTDLL:-}"
local_sai_module="${BOXEDVN_ROOT}/build/wine11-sai-history/ntdll.so"
if [[ -z "$module" && -f "$local_sai_module" ]]; then
    module="$local_sai_module"
fi

cp "$wine_cache/wine11.zip" "$destination/boxedwine.zip"
if [[ -n "$module" ]]; then
    # The downloaded ZIP stays pinned and untouched. A locally built ELF
    # can replace exactly one member in this local-use build.
    require_file "$module"
    require_command zip
    python3 - "$module" <<'PYTHON'
from pathlib import Path
import sys

data = Path(sys.argv[1]).read_bytes()
if (not data.startswith(b"\x7fELF\x01\x01") or data[16:20] != b"\x03\0\x03\0"
        or b"wine-11.0\0" not in data):
    sys.exit("The local overlay must be a Wine 11.0 i386 ELF shared object.")
PYTHON
    overlay=$(mktemp -d)
    trap 'rm -r -- "$overlay"' EXIT
    member=opt/wine/lib/wine/i386-unix/ntdll.so
    mkdir -p "$overlay/$(dirname "$member")"
    cp "$module" "$overlay/$member"
    archive="$(cd "$destination" && pwd)/boxedwine.zip"
    (cd "$overlay" && zip -q "$archive" "$member")
    cmp "$module" <(unzip -p "$archive" "$member")
    printf '  ok local Wine 11.0 ntdll.so included: %s\n' "$(shasum -a 256 "$module" | awk '{print $1}')"
fi
cp "$cache/$font" "$destination/Fonts/$font"
cp "$cache/Noto-OFL.txt" "$destination/Fonts/OFL.txt"
cat > "$destination/Fonts/NOTICE.txt" <<'NOTICE'
Noto Sans CJK JP Regular (unmodified)
Copyright 2014-2021 Adobe (http://www.adobe.com/).
SIL Open Font License 1.1; see OFL.txt.
NOTICE
cat > "$destination/LOCAL-USE.txt" <<NOTICE
Local-use BoxedVN build, not a cleared redistribution package.
Root filesystem: $description
Original archive: $wine_url
SHA-256: $wine_sha
The archive contains Wine and other third-party packages. A per-package
license and corresponding-source review is required before redistribution.
Noto font source: $BOXEDVN_NOTO_CJK_BASE
NOTICE
if [[ -n "$module" ]]; then
    printf '%s\n' "Local replacement: Wine 11.0 i386 ntdll.so (not in original archive)." \
        >> "$destination/LOCAL-USE.txt"
fi

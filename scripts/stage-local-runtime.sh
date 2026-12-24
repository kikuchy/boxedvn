#!/usr/bin/env bash
# Stage pinned Wine 11 and one unmodified Japanese font for local use.
# GPLv2; see license.txt.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
source "${BOXEDVN_SCRIPT_DIR}/dependencies.lock.sh"

[[ $# -ge 1 ]] || die "Usage: stage-local-runtime.sh DESTINATION [--cached-only] [--require-patched-wine]"
destination=$1
shift
cached_only=false
require_patched_wine=false
for option in "$@"; do
    case "$option" in
        --cached-only) cached_only=true ;;
        --require-patched-wine) require_patched_wine=true ;;
        *) die "Unknown argument: $option" ;;
    esac
done
cache="${BOXEDVN_THIRD_PARTY}/local-runtime"
wine_cache="${BOXEDVN_THIRD_PARTY}/rootfs"
font=NotoSansCJKjp-Regular.otf
# Use optional local Wine modules without changing the pinned download.
ntdll="${BOXEDVN_WINE11_LOCAL_NTDLL:-}"
win32u="${BOXEDVN_WINE11_LOCAL_WIN32U:-}"
local_sai_module="${BOXEDVN_ROOT}/build/wine11-sai-history/ntdll.so"
local_monitor_module="${BOXEDVN_ROOT}/build/wine11-live-monitor/win32u.so"
if [[ -z "$ntdll" && -f "$local_sai_module" ]]; then ntdll="$local_sai_module"; fi
if [[ -z "$win32u" && -f "$local_monitor_module" ]]; then win32u="$local_monitor_module"; fi

if [[ $require_patched_wine == true ]]; then
    require_file "${ntdll:-$local_sai_module}" \
        "Build ntdll.so with the in-place rename patch or set BOXEDVN_WINE11_LOCAL_NTDLL."
    require_file "${win32u:-$local_monitor_module}" \
        "Build win32u.so with the maximized-window reflow patch or set BOXEDVN_WINE11_LOCAL_WIN32U."
fi

wine_pin=""
for entry in "${BOXEDVN_ROOTFS_ENTRIES[@]}"; do
    if [[ ${entry%%|*} == wine11 ]]; then wine_pin=$entry; break; fi
done
[[ -n $wine_pin ]] || die "No pinned Wine 11 root filesystem."
IFS='|' read -r id wine_url wine_sha wine_bytes description <<< "$wine_pin"
if [[ $cached_only == true ]]; then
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

validate_wine_module() {
    local module=$1 name=$2 marker=$3
    local member="opt/wine/lib/wine/i386-unix/$name"
    require_file "$module"
    python3 - "$module" "$marker" <<'PYTHON'
from pathlib import Path
import sys

data = Path(sys.argv[1]).read_bytes()
if (not data.startswith(b"\x7fELF\x01\x01") or data[16:20] != b"\x03\0\x03\0"
        or sys.argv[2].encode() + b"\0" not in data):
    sys.exit(f"The local overlay must be the expected Wine 11.0 i386 ELF module: {sys.argv[1]}")
PYTHON
    unzip -Z1 "$wine_cache/wine11.zip" "$member" >/dev/null
    if [[ $require_patched_wine == true ]] && cmp -s "$module" <(unzip -p "$wine_cache/wine11.zip" "$member"); then
        die "Required patched $name is identical to the pinned stock module."
    fi
}

if [[ -n "$ntdll" || -n "$win32u" ]]; then
    require_command zip
    if [[ -n "$ntdll" ]]; then validate_wine_module "$ntdll" ntdll.so wine-11.0; fi
    if [[ -n "$win32u" ]]; then validate_wine_module "$win32u" win32u.so BOXEDVN_LIVE_MONITOR_REFLOW_ABI_109; fi
fi

mkdir -p "$destination/Fonts"
cp "$wine_cache/wine11.zip" "$destination/boxedwine.zip"
if [[ -n "$ntdll" || -n "$win32u" ]]; then
    overlay=$(mktemp -d)
    trap 'rm -r -- "$overlay"' EXIT
    archive="$(cd "$destination" && pwd)/boxedwine.zip"

    overlay_wine_module() {
        local module=$1 name=$2
        local member="opt/wine/lib/wine/i386-unix/$name"
        mkdir -p "$overlay/$(dirname "$member")"
        cp "$module" "$overlay/$member"
        (cd "$overlay" && zip -q "$archive" "$member")
        cmp "$module" <(unzip -p "$archive" "$member")
        printf '  ok local Wine 11.0 %s included: %s\n' "$name" "$(shasum -a 256 "$module" | awk '{print $1}')"
    }

    if [[ -n "$ntdll" ]]; then overlay_wine_module "$ntdll" ntdll.so; fi
    if [[ -n "$win32u" ]]; then overlay_wine_module "$win32u" win32u.so; fi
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
if [[ -n "$ntdll" ]]; then
    printf '%s\n' "Local replacement: Wine 11.0 i386 ntdll.so (not in original archive)." \
        >> "$destination/LOCAL-USE.txt"
fi
if [[ -n "$win32u" ]]; then
    printf '%s\n' "Local replacement: Wine 11.0 i386 win32u.so (not in original archive)." \
        >> "$destination/LOCAL-USE.txt"
fi

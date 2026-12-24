#!/usr/bin/env bash
# BoxedVN: build the IA-32 interpreter app for iOS Simulator on Apple Silicon.
# GPLv2; see license.txt.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
source "${BOXEDVN_SCRIPT_DIR}/dependencies.lock.sh"

usage() {
    cat <<'HELP'
Usage: scripts/build-ios-simulator.sh [--skip-dependencies] [--require-tablet] [--bundle-local-runtime] [--require-patched-wine] [--run UDID]
Builds a Release Simulator .app without Apple Developer provisioning.
--require-tablet builds and bundles the 32-bit WinTab DLL (requires MinGW).
--run UDID installs and launches it on the specified booted iOS Simulator.
--bundle-local-runtime includes the pinned Wine 11 and Noto Sans CJK JP for local use.
  Uses build/wine11-sai-history/ntdll.so if present, or an explicit
  BOXEDVN_WINE11_LOCAL_NTDLL for a locally built Wine 11.0 i386 module.
  Uses build/wine11-live-monitor/win32u.so if present, or an explicit
  BOXEDVN_WINE11_LOCAL_WIN32U for the patched Wine 11.0 i386 window manager.
--require-patched-wine requires both local modules in the bundled runtime.
This build does not generate an IPA.
HELP
}

skip_dependencies=0
require_tablet=0
bundle_local_runtime=false
require_patched_wine=false
simulator_udid=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --skip-dependencies) skip_dependencies=1; shift ;;
        --require-tablet) require_tablet=1; shift ;;
        --bundle-local-runtime) bundle_local_runtime=true; shift ;;
        --require-patched-wine) require_patched_wine=true; shift ;;
        --run)
            [[ $# -ge 2 && "$2" =~ ^[[:xdigit:]]{8}(-[[:xdigit:]]{4}){3}-[[:xdigit:]]{12}$ ]] \
                || die "Pass the UDID of a booted iOS Simulator (xcrun simctl list devices booted)."
            simulator_udid="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) die "Unknown argument '$1'. Run with --help." ;;
    esac
done

if [[ $require_patched_wine == true && $bundle_local_runtime != true ]]; then
    die "--require-patched-wine requires --bundle-local-runtime."
fi

require_macos
[[ "$(uname -m)" == arm64 ]] \
    || die "Run in a native Apple Silicon terminal, not under Rosetta."
for tool in cmake ninja xcodebuild xcrun python3; do
    require_command "$tool"
done
xcrun --sdk iphonesimulator --show-sdk-path >/dev/null \
    || die "The iOS Simulator SDK was not found. Check xcode-select -p and install iOS support in Xcode."

out="${BOXEDVN_ROOT}/build/ios-simulator-Release"
if [[ $require_tablet -eq 1 ]]; then
    require_command "${MINGW_CC:-i686-w64-mingw32-gcc}" \
        "Install the IA-32 MinGW compiler (brew install mingw-w64), or set MINGW_CC."
fi
mkdir -p "$out" "$BOXEDVN_THIRD_PARTY"
BOXEDVN_THIRD_PARTY="$(cd "$BOXEDVN_THIRD_PARTY" && pwd)"
# Use the pinned dependency fetcher, but never use its iPhoneOS SDL build.
if [[ $skip_dependencies -eq 0 ]]; then
    "${BOXEDVN_SCRIPT_DIR}/fetch-dependencies.sh" --platform ios-simulator --configuration Release
fi
sdl="${BOXEDVN_THIRD_PARTY}/prefix/ios-simulator"
molten_root="${BOXEDVN_THIRD_PARTY}/src/MoltenVK-ios-${BOXEDVN_MOLTENVK_VERSION}"
xcodegen="${BOXEDVN_THIRD_PARTY}/xcodegen-${BOXEDVN_XCODEGEN_VERSION}/bin/xcodegen"
require_file "$sdl/lib/libSDL2.a" "Run again without --skip-dependencies."
[[ -x "$xcodegen" ]] || die "Pinned XcodeGen not found; run again without --skip-dependencies."

# The iPhoneOS archive is intentionally device-only. The upstream "all"
# release is built with iossim as well; download it once and extract only the
# static iOS Simulator archive, not the other platforms or dynamic libraries.
molten_all="${BOXEDVN_THIRD_PARTY}/downloads/MoltenVK-all-${BOXEDVN_MOLTENVK_VERSION}.tar"
if [[ $skip_dependencies -eq 0 ]]; then
    download_pinned "$BOXEDVN_MOLTENVK_ALL_URL" "$molten_all" "$BOXEDVN_MOLTENVK_ALL_SHA256"
else
    require_file "$molten_all" "Run again without --skip-dependencies."
    verify_sha256 "$molten_all" "$BOXEDVN_MOLTENVK_ALL_SHA256"
fi
molten_sim="$out/libMoltenVK-simulator.a"
python3 - "$molten_all" "$molten_sim" <<'PYTHON'
import pathlib
import plistlib
import shutil
import sys
import tarfile

archive, destination = sys.argv[1:]
suffix = ("static", "MoltenVK.xcframework", "Info.plist")
with tarfile.open(archive, "r:") as package:
    members = {pathlib.PurePosixPath(m.name): m for m in package if m.isfile()}
    for path, manifest in members.items():
        if path.parts[-3:] != suffix:
            continue
        with package.extractfile(manifest) as stream:
            entries = plistlib.load(stream)["AvailableLibraries"]
        for entry in entries:
            if (entry["SupportedPlatform"] == "ios"
                    and entry.get("SupportedPlatformVariant") == "simulator"
                    and "arm64" in entry["SupportedArchitectures"]):
                library = path.parent / entry["LibraryIdentifier"] / entry["LibraryPath"]
                member = members.get(library)
                if member is None:
                    sys.exit(f"Simulator MoltenVK library is missing from the release: {library}")
                with package.extractfile(member) as source, open(destination, "wb") as output:
                    shutil.copyfileobj(source, output)
                print(f"Selected MoltenVK iOS Simulator archive: {library}")
                sys.exit(0)
sys.exit("The pinned all-platform MoltenVK archive has no static iOS Simulator arm64 library.")
PYTHON
require_file "$molten_sim"
# libtool would otherwise also merge any Intel objects in the universal archive.
molten_thin="$out/libMoltenVK-arm64.a"
case "$(xcrun lipo -archs "$molten_sim")" in
    arm64) cp "$molten_sim" "$molten_thin" ;;
    *) xcrun lipo "$molten_sim" -thin arm64 -output "$molten_thin" ;;
esac

cmake -S "$BOXEDVN_ROOT" -B "$out/cmake" -G Ninja \
    -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphonesimulator \
    -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 \
    -DCMAKE_BUILD_TYPE=Release -DBOXEDVN_INTERPRETER=ON \
    -DBOXEDVN_ENABLE_FEX64=OFF -DBOXEDVN_ENABLE_GUEST_X64=OFF \
    -DBOXEDVN_BUILD_TESTS=OFF -DBOXEDVN_BUILD_RUNTIME=ON \
    -DBOXEDVN_SDL2_ROOT="$sdl" -DBOXEDVN_MOLTENVK_ROOT="$molten_root" \
    -DBOXEDVN_MOLTENVK_SIMULATOR_LIBRARY="$molten_thin" 2>&1 | tee "$out/cmake-configure.log"
cmake --build "$out/cmake" --target boxedvn_merged --parallel "$(sysctl -n hw.ncpu)" \
    2>&1 | tee "$out/cmake-build.log"
require_file "$out/cmake/libboxedvn.a"

# Stage only the frontend inputs. Never overwrite ios/BoxedVN.xcodeproj or
# change the device's bundled resources/signing settings.
stage="$out/xcode"
mkdir -p "$stage/ios/app"
for path in Sources Resources Info.plist BoxedVN-Bridging-Header.h; do
    ln -sfn "$BOXEDVN_ROOT/ios/app/$path" "$stage/ios/app/$path"
done
ln -sfn "$BOXEDVN_ROOT/ios/runtime" "$stage/ios/runtime"
ln -sfn "$BOXEDVN_ROOT/THIRD_PARTY_NOTICES.md" "$stage/THIRD_PARTY_NOTICES.md"
ln -sfn "$BOXEDVN_THIRD_PARTY" "$stage/third_party"
for fragment in wine64 dxvk tablet local-runtime; do
    cp "$BOXEDVN_ROOT/ios/resources-$fragment.yml" "$stage/ios/"
done
# Keep the generated app's Windows resource separate from the device build.
# resources-tablet.yml resolves ../build/tablet relative to the staged ios/.
tablet_stage="$stage/build/tablet"
include_tablet=false
if [[ $require_tablet -eq 1 ]]; then
    "${BOXEDVN_SCRIPT_DIR}/build-tablet.sh" "$tablet_stage"
    require_file "$tablet_stage/wintab32.dll"
    include_tablet=true
fi
local_runtime="$stage/build/local-runtime/BoxedVNLocalRuntime"
if [[ $bundle_local_runtime == true ]]; then
    stage_args=("$local_runtime")
    if [[ $skip_dependencies -eq 1 ]]; then stage_args+=(--cached-only); fi
    if [[ $require_patched_wine == true ]]; then stage_args+=(--require-patched-wine); fi
    "${BOXEDVN_SCRIPT_DIR}/stage-local-runtime.sh" "${stage_args[@]}"
fi
# A separate bundle ID keeps the Simulator's app data distinct.
sed -e 's/^    SUPPORTED_PLATFORMS: iphoneos$/    SUPPORTED_PLATFORMS: iphonesimulator/' \
    -e '/^    SUPPORTED_PLATFORMS: iphonesimulator$/a\
    BVN_INCLUDE_DIR: $(SRCROOT)/runtime/include\
    BVN_LIBRARY_DIR: $(SRCROOT)/../../cmake
' \
    -e 's/^        PRODUCT_BUNDLE_IDENTIFIER: org\.boxedwine\.boxedvn$/        PRODUCT_BUNDLE_IDENTIFIER: org.boxedwine.boxedvn.simulator/' \
    -e '/^[[:space:]]*- sdk: MetalFX[.]framework[[:space:]]*$/d' \
    "$BOXEDVN_ROOT/ios/project.yml" > "$stage/ios/project.yml"
grep -qx '    SUPPORTED_PLATFORMS: iphonesimulator' "$stage/ios/project.yml" \
    || die "The project platform declaration changed."
grep -qx '        PRODUCT_BUNDLE_IDENTIFIER: org.boxedwine.boxedvn.simulator' "$stage/ios/project.yml" \
    || die "The project bundle ID declaration changed."
(
    cd "$stage/ios"
    BVN_INCLUDE_WINE64=false BVN_INCLUDE_DXVK=false BVN_INCLUDE_TABLET="$include_tablet" \
        BVN_INCLUDE_LOCAL_RUNTIME="$bundle_local_runtime" \
        "$xcodegen" generate --spec project.yml --project . --quiet
)
project="$stage/ios/BoxedVN.xcodeproj"
require_file "$project/project.pbxproj"
revision="$(git -C "$BOXEDVN_ROOT" rev-parse --short=8 HEAD 2>/dev/null || printf unknown)"
if [[ "$revision" != unknown ]] && ! git -C "$BOXEDVN_ROOT" diff --quiet HEAD; then
    revision="$revision+dirty"
fi
xcodebuild -project "$project" -scheme BoxedVN -configuration Release \
    -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$out/DerivedData" \
    BVN_INCLUDE_DIR="$BOXEDVN_ROOT/ios/runtime/include" \
    BVN_LIBRARY_DIR="$out/cmake" BVN_BUILD_REVISION="$revision" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    DEVELOPMENT_TEAM="" build 2>&1 | tee "$out/xcodebuild.log"
app="$out/DerivedData/Build/Products/Release-iphonesimulator/BoxedVN.app"
require_file "$app/BoxedVN"
validate_local_runtime_bundle "$app" "$local_runtime" "$bundle_local_runtime"
if [[ $require_tablet -eq 1 ]]; then
    require_file "$app/wintab32.dll" "Xcode did not copy the WinTab resource."
    cmp "$tablet_stage/wintab32.dll" "$app/wintab32.dll" \
        || die "The app does not contain the WinTab driver built for this run."
fi
# Apple tool output uses the Mach-O platform rather than just the CPU type.
xcrun vtool -show-build "$app/BoxedVN" | grep -Ei 'platform[[:space:]]+(IOSSIMULATOR|iOS[-[:space:]]Simulator|7)([[:space:]]|$)' >/dev/null \
    || die "The produced executable is not marked as iOS Simulator."
ok "$app"

if [[ -n "$simulator_udid" ]]; then
    xcrun simctl install "$simulator_udid" "$app"
    xcrun simctl launch "$simulator_udid" org.boxedwine.boxedvn.simulator
fi

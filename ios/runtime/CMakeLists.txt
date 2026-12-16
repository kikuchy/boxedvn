# boxedvn_runtime: the narrow C ABI between the Apple frontend and the
# Boxedwine C++ core.  Swift only ever sees BVNRuntime.h.

if(NOT BOXEDVN_TARGET_IOS)
    # The runtime bridge is UIKit/SDL-lifecycle specific.  On macOS the core is
    # built for compile validation only.
    return()
endif()

add_library(boxedvn_runtime STATIC
    src/BVNRuntime.mm
    src/BVNLaunchArguments.cpp
    src/BVNLog.mm
    src/BVNMemory.mm
    src/BVNPaths.mm
    src/BVNImport.mm
    src/BVNMacPlatformShim.mm
    src/BVNMain.mm
    src/BVNAppDelegate.mm
    src/BVNGuestOverlay.mm
    src/BVNDXMTDisplay.m
    src/BVNFEXBackend.mm
    src/BVNFEXCPU64Adapter.mm
    src/BVNFEX32VirtualMemory.mm
)

# Read BOXEDWINE_VERSION_STR straight out of the upstream header so the value
# the UI reports can never drift from the core it is linked against.
file(READ "${BOXEDWINE_ROOT}/include/boxedwine.h" _boxedwine_header)
string(REGEX MATCH "#define BOXEDWINE_VERSION_STR \"([^\"]+)\""
       _version_match "${_boxedwine_header}")
if(NOT CMAKE_MATCH_1)
    message(FATAL_ERROR
        "Could not read BOXEDWINE_VERSION_STR from include/boxedwine.h. "
        "The upstream header layout changed.")
endif()
set(BOXEDWINE_VERSION_STRING "${CMAKE_MATCH_1}")
message(STATUS "BoxedVN: Boxedwine core version = ${BOXEDWINE_VERSION_STRING}")

target_compile_definitions(boxedvn_runtime PRIVATE
    BVN_BOXEDWINE_VERSION="${BOXEDWINE_VERSION_STRING}"
)
if(BOXEDVN_INTERPRETER)
    target_sources(boxedvn_runtime PRIVATE src/BVNInterpreter.cpp)
else()
    target_sources(boxedvn_runtime PRIVATE src/BVNJIT.mm src/BVNExecMemory.cpp
        src/BVNJitArenaPlan.cpp src/BVNRangeAllocator.cpp)
    target_compile_definitions(boxedvn_runtime PRIVATE BOXEDWINE_JIT)
    set(jit_archive "$<TARGET_FILE:boxedwine_asmjit>")
    set(jit_target boxedwine_asmjit)
endif()

target_include_directories(boxedvn_runtime PUBLIC
    "${CMAKE_CURRENT_SOURCE_DIR}/include"
)

set(BOXEDVN_FEX64_ARCHIVES "")
if(BOXEDVN_ENABLE_FEX64)
    if(NOT BOXEDVN_FEX64_ROOT)
        message(FATAL_ERROR
            "BOXEDVN_ENABLE_FEX64=ON requires BOXEDVN_FEX64_ROOT to point "
            "at the staged FEX iPhoneOS prefix.")
    endif()
    if(NOT EXISTS "${BOXEDVN_FEX64_ROOT}/include/FEXCore/Core/Context.h")
        message(FATAL_ERROR
            "FEX public headers were not found under ${BOXEDVN_FEX64_ROOT}/include")
    endif()
    if(NOT EXISTS "${BOXEDVN_FEX64_ROOT}/lib/libFEXCore.a")
        message(FATAL_ERROR
            "libFEXCore.a was not found under ${BOXEDVN_FEX64_ROOT}/lib")
    endif()
    file(GLOB BOXEDVN_FEX64_ARCHIVES CONFIGURE_DEPENDS
        "${BOXEDVN_FEX64_ROOT}/lib/*.a")
    target_include_directories(boxedvn_runtime PRIVATE
        "${BOXEDVN_FEX64_ROOT}/include")
    target_compile_definitions(boxedvn_runtime PRIVATE
        BOXEDVN_ENABLE_FEX64=1)
    target_link_libraries(boxedvn_runtime PUBLIC ${BOXEDVN_FEX64_ARCHIVES})
    message(STATUS "BoxedVN: optional FEX64 translator enabled")
endif()

if(BOXEDVN_DXMT_NATIVE_ARCHIVE)
    # The archive contains the iPhoneOS winemetal unix-call implementation;
    # keep it adjacent to FEX in the merged archive so the core's reserved
    # x86-64 host-call dispatcher can resolve the table at link time.
    list(APPEND BOXEDVN_FEX64_ARCHIVES "${BOXEDVN_DXMT_NATIVE_ARCHIVE}")
    target_link_libraries(boxedvn_runtime PUBLIC
        "${BOXEDVN_DXMT_NATIVE_ARCHIVE}")
endif()

target_link_libraries(boxedvn_runtime PUBLIC
    boxedwine_core
    boxedvn_support
)

find_library(UIKIT_FRAMEWORK UIKit REQUIRED)
find_library(AVFAUDIO_FRAMEWORK AVFoundation REQUIRED)
find_library(GAMECONTROLLER_FRAMEWORK GameController REQUIRED)
find_library(METAL_FRAMEWORK Metal REQUIRED)
# MetalFX is part of the device graphics path, not the IA-32 Simulator app.
if(NOT BOXEDVN_TARGET_IOS_SIMULATOR)
    find_library(METALFX_FRAMEWORK MetalFX REQUIRED)
    target_link_libraries(boxedvn_runtime PUBLIC ${METALFX_FRAMEWORK})
endif()
find_library(QUARTZCORE_FRAMEWORK QuartzCore REQUIRED)
find_library(COREGRAPHICS_FRAMEWORK CoreGraphics REQUIRED)
find_library(COREMOTION_FRAMEWORK CoreMotion REQUIRED)
find_library(COREHAPTICS_FRAMEWORK CoreHaptics REQUIRED)
find_library(OPENGLES_FRAMEWORK OpenGLES REQUIRED)
find_library(IMAGEIO_FRAMEWORK ImageIO REQUIRED)
find_library(IOSURFACE_FRAMEWORK IOSurface REQUIRED)
find_library(UNIFORMTYPE_FRAMEWORK UniformTypeIdentifiers REQUIRED)
find_library(SECURITY_FRAMEWORK Security REQUIRED)
find_library(SQLITE3_LIBRARY sqlite3 REQUIRED)

target_link_libraries(boxedvn_runtime PUBLIC
    ${UIKIT_FRAMEWORK}
    ${AVFAUDIO_FRAMEWORK}
    ${GAMECONTROLLER_FRAMEWORK}
    ${METAL_FRAMEWORK}
    ${QUARTZCORE_FRAMEWORK}
    ${COREGRAPHICS_FRAMEWORK}
    ${COREMOTION_FRAMEWORK}
    ${COREHAPTICS_FRAMEWORK}
    ${OPENGLES_FRAMEWORK}
    ${IMAGEIO_FRAMEWORK}
    ${IOSURFACE_FRAMEWORK}
    ${UNIFORMTYPE_FRAMEWORK}
    ${SECURITY_FRAMEWORK}
    ${SQLITE3_LIBRARY}
)

target_compile_options(boxedvn_runtime PRIVATE -Wall -Wextra -Wno-unused-parameter)

# CMake does not enable ARC on its own.  The runtime bridge is written for ARC;
# the Boxedwine core it links against is plain C++ and unaffected.
target_compile_options(boxedvn_runtime PRIVATE
    $<$<COMPILE_LANGUAGE:OBJC,OBJCXX>:-fobjc-arc>)

# ---------------------------------------------------------------------------
# Bundle every static library the app shell needs into one archive, so the
# XcodeGen project has a single link input that never needs updating when the
# CMake target graph changes.
# ---------------------------------------------------------------------------
set(BOXEDVN_MERGED_LIB "${CMAKE_BINARY_DIR}/libboxedvn.a")

add_custom_command(
    OUTPUT "${BOXEDVN_MERGED_LIB}"
    COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/../../scripts/merge-static-libs.sh"
            "${BOXEDVN_MERGED_LIB}"
            $<TARGET_FILE:boxedvn_runtime>
            $<TARGET_FILE:boxedwine_core>
            $<TARGET_FILE:boxedvn_support>
            $<TARGET_FILE:boxedwine_zlib>
            $<TARGET_FILE:boxedwine_softfloat>
            ${jit_archive}
            $<TARGET_FILE:boxedwine_pugixml>
            "${BOXEDVN_SDL2_LIBRARY}"
            "${BOXEDVN_MOLTENVK_LIBRARY}"
            ${BOXEDVN_FEX64_ARCHIVES}
    DEPENDS boxedvn_runtime boxedwine_core boxedvn_support
            boxedwine_zlib boxedwine_softfloat ${jit_target}
            boxedwine_pugixml ${BOXEDVN_FEX64_ARCHIVES}
    COMMENT "Merging BoxedVN static libraries into libboxedvn.a"
    VERBATIM
)

add_custom_target(boxedvn_merged ALL DEPENDS "${BOXEDVN_MERGED_LIB}")

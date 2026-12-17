#!/usr/bin/env bash
# BoxedVN: standalone tests for installing the WinTab driver into a prefix.
# Copyright (C) 2026 The BoxedWine Team. GPLv2 or later; see license.txt.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "${out}"' EXIT
compiler=(xcrun swiftc)
if [[ "$(uname -s)" != Darwin ]]; then compiler=(swiftc); fi
"${compiler[@]}" -swift-version 5 \
    "${root}/ios/app/Sources/WinTabDriver.swift" \
    "${root}/ios/tests/test_wintab_driver.swift" -o "${out}/test-wintab-driver"
"${out}/test-wintab-driver"

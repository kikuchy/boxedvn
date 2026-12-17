#!/usr/bin/env bash
# BoxedVN: standalone tests for portable and legacy shortcut paths.
# Copyright (C) 2026 The BoxedWine Team. GPLv2 or later; see license.txt.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "${out}"' EXIT
compiler=(xcrun swiftc)
if [[ "$(uname -s)" != Darwin ]]; then compiler=(swiftc); fi
"${compiler[@]}" -swift-version 5 \
    "${root}/ios/app/Sources/ShortcutStoragePath.swift" \
    "${root}/ios/tests/test_shortcut_storage.swift" -o "${out}/test-shortcut-storage"
"${out}/test-shortcut-storage"

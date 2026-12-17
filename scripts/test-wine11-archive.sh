#!/usr/bin/env bash
# BoxedVN: standalone tests for the Wine 11 download verifier on macOS.
# Copyright (C) 2026 The BoxedWine Team. GPLv2 or later; see license.txt.
# Optionally pass a downloaded v64 ZIP, or --download for the live HTTPS test.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "${out}"' EXIT
xcrun swiftc -swift-version 5 \
    "${root}/ios/app/Sources/Wine11Archive.swift" \
    "${root}/ios/tests/test_wine11_archive.swift" -o "${out}/test-wine11-archive"
"${out}/test-wine11-archive" "$@"

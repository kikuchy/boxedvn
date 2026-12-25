#!/bin/bash
set -euo pipefail
testdir="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cp "$testdir/drive-revision.swift" "$tmp/main.swift"
swiftc "$testdir/../App/FolderDrive.swift" "$tmp/main.swift" -o "$tmp/probe"
"$tmp/probe"

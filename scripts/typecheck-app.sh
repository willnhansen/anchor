#!/usr/bin/env bash
# Typechecks the app against the macOS SDK with a SwiftData shim. For machines without Xcode;
# with Xcode installed, prefer a real `xcodebuild build`. Exits non-zero on any error.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
swift build --package-path Packages/AnchorCore >/dev/null
MOD="$(swift build --package-path Packages/AnchorCore --show-bin-path)/Modules"
python3 -I scripts/typecheck/prep.py App "$OUT/App"
for version in 5 6; do
  swiftc -typecheck -swift-version "$version" -target arm64-apple-macosx14.0 -sdk "$(xcrun --show-sdk-path)" \
    -I "$MOD" scripts/typecheck/Shim.swift $(find "$OUT/App" -name '*.swift')
  echo "Swift $version: OK"
done

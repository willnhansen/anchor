#!/usr/bin/env bash
# Runs the AnchorCore unit tests. Works with full Xcode or with Command Line Tools only
# (CLT ships Swift Testing but doesn't put it on the default search path).
set -euo pipefail
cd "$(dirname "$0")/.."

DEV="$(xcode-select -p)"
if [[ "$DEV" == *CommandLineTools* ]]; then
  D="$DEV/Library/Developer"
  exec swift test --package-path Packages/AnchorCore \
    -Xswiftc -F"$D/Frameworks" -Xlinker -F"$D/Frameworks" \
    -Xlinker -rpath -Xlinker "$D/Frameworks" -Xlinker -rpath -Xlinker "$D/usr/lib" "$@"
fi
exec swift test --package-path Packages/AnchorCore "$@"

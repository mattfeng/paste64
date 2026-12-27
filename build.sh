#!/bin/bash
# Build a local, ad-hoc-signed macOS application for this Mac's architecture.
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then
    echo "Paste64 must be built on macOS." >&2
    exit 1
fi
if ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "Install Apple's command-line developer tools: xcode-select --install" >&2
    exit 1
fi
output="$PWD/build/Paste64.app"
mkdir -p "$output/Contents/MacOS"
cp Info.plist "$output/Contents/Info.plist"
arch="$(uname -m)"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
xcrun --sdk macosx swiftc -swift-version 5 -O \
    -sdk "$sdk" -target "${arch}-apple-macos13.0" \
    -framework AppKit -framework SwiftUI -framework ApplicationServices \
    -framework CoreGraphics -framework ImageIO -framework UniformTypeIdentifiers \
    Sources/*.swift -o "$output/Contents/MacOS/Paste64"
codesign --force --sign - --timestamp=none "$output"
codesign --verify --strict "$output"
printf '\nBuilt: %s\n' "$output"
printf 'Move Paste64.app to Applications, then open it.\n'


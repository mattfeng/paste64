#!/bin/bash
# Run deterministic codec checks. Does not read or alter the system clipboard.
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then
    echo "Codec tests use Apple's ImageIO and require macOS." >&2
    exit 1
fi
mkdir -p build
xcrun --sdk macosx swiftc -swift-version 5 \
    -framework ImageIO -framework UniformTypeIdentifiers \
    Sources/ClipboardCodec.swift Tests/CodecTests.swift -o build/CodecTests
build/CodecTests

#!/bin/bash
# Builds the reader from the app's own files, for Mac Catalyst.
set -e
SDK=$(xcrun --sdk macosx --show-sdk-path); S=$SDK/System/iOSSupport
DEV=$(xcode-select -p)
FILES=$(find Hephaestus -name '*.swift' ! -name HephaestusApp.swift)
xcrun swiftc -Onone -DDEBUG $FLAGS -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault -enable-upcoming-feature InferIsolatedConformances -enable-upcoming-feature MemberImportVisibility \
  -target $(uname -m)-apple-ios18.0-macabi -sdk $SDK -Fsystem $S/System/Library/Frameworks -I $S/usr/lib/swift -L $S/usr/lib/swift \
  -plugin-path $DEV/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins \
  -module-name Hephaestus $FILES scratch/main.swift -o /tmp/read > /tmp/build.log 2>&1 || { grep -E "error" /tmp/build.log | sort -u | head -40; exit 1; }

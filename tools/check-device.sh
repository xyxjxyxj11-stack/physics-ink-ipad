#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
xcrun --sdk iphoneos swiftc -swift-version 5 -typecheck -parse-as-library -module-name PhysicsInk -sdk "$sdk" -target arm64-apple-ios18.0 物理板书.swiftpm/Core/*.swift 物理板书.swiftpm/App/*.swift

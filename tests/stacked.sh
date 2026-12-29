#!/bin/zsh
# Run from any directory. Uses the in-tree fixture PNGs, no model download.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp/stacked
swiftc -swift-version 5 -O 物理板书.swiftpm/Core/{InkImage,Layout}.swift tests/stacked.swift -o tmp/stacked/run
tmp/stacked/run --strict "$@"

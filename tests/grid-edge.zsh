#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp/grid-edge
swiftc -j 2 -O -swift-version 5 物理板书.swiftpm/Core/*.swift tests/greek-fixture.swift tests/grid-edge.swift -o tmp/grid-edge/run
tmp/grid-edge/run "$@"

#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp/grid-physics
swiftc -O -swift-version 5 物理板书.swiftpm/Core/*.swift tests/greek-fixture.swift tests/greek-pen.swift tests/grid-physics.swift -o tmp/grid-physics/run
tmp/grid-physics/run "$@" | tee tmp/grid-physics/results.tsv

#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp/free-scale
swiftc -j 2 -whole-module-optimization -Onone -swift-version 5 物理板书.swiftpm/Core/*.swift tests/greek-fixture.swift tests/free-scale.swift -o tmp/free-scale/run
tmp/free-scale/run "$@"

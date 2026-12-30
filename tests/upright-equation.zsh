#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
out=tmp/upright-equation
mkdir -p "$out"
swiftc -j 2 -whole-module-optimization -swift-version 5 物理板书.swiftpm/Core/*.swift tests/greek-fixture.swift tests/upright-equation.swift -o "$out/test"
"$out/test"

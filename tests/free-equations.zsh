#!/bin/zsh
# From any directory. --record stores a reference. --compare checks this checkout against it.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp/free-equations
nice -n 10 swiftc -j 2 -O -whole-module-optimization -num-threads 2 -swift-version 5 \
    物理板书.swiftpm/Core/*.swift tests/free-equations.swift -o tmp/free-equations/run
exec nice -n 10 tmp/free-equations/run "$@"

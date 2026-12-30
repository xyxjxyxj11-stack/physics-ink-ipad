#!/bin/zsh
# Synthetic Core ML exercise. A local TSV baseline may be supplied for a strict comparison.
set -euo pipefail
cd "$(dirname "$0")/.."
d=tmp/grid-english
mkdir -p "$d"
swiftc -j 2 -whole-module-optimization -swift-version 5 物理板书.swiftpm/Core/*.swift \
  tests/greek-fixture.swift tests/grid-english.swift -o "$d/probe"
"$d/probe" --guards
"$d/probe" --compare-hints > "$d/hint-comparison.tsv"
"$d/probe" --pen > "$d/pen.tsv"
python3 tests/grid-english-report.py "$d/pen.tsv"
"$d/probe" > "$d/results.tsv"
python3 tests/grid-english-report.py "$d/results.tsv" "$@"

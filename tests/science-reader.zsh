#!/bin/zsh
# Exercise the same CoreML assets and PageEngine used by the app on generated glyphs.
set -euo pipefail
cd "$(dirname "$0")/.."
out=tmp/science-reader
mkdir -p "$out"
swiftc -O -swift-version 5 物理板书.swiftpm/Core/*.swift tests/greek-fixture.swift tests/science-reader.swift -o "$out/run"
result="$out/results.tsv"
for option in "$@"; do
    if [[ "$option" == --extra ]]; then result="$out/extra.tsv"; fi
    if [[ "$option" == --elements ]]; then result="$out/elements.tsv"; fi
done
"$out/run" "$@" > "$result" || { tail -12 "$result"; exit 1; }
grep -E '^ROW|^PASS|^EXTRA|^ELEMENTS|[[:space:]]miss[[:space:]]' "$result"

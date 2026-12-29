#!/bin/zsh
# --ial adds 20 extra physics equations, including deliberate V/v and P/p contrasts.
# --sweep evaluates the raw math model separately with nine preprocessing policies.
set -euo pipefail
cd "$(dirname "$0")/.."
out=tmp/handmath
if [[ "$*" = *--ial* ]]; then out="$out/ial"; fi
if [[ "$*" = *--custom* ]]; then out=tmp/handmath/custom; fi
python3 tests/handmath.py "$@"
swiftc -swift-version 5 -O 物理板书.swiftpm/Core/*.swift tests/handmath.swift -o "$out/run"
"$out/run" "$@" --engine >"$out/engine.tsv"
if [[ "$*" = *--sweep* ]]; then
    "$out/run" "$@" --sweep >"$out/candidates.tsv"
fi
python3 tests/handmath_report.py "$@"

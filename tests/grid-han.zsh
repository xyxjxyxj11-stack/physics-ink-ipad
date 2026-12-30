#!/bin/zsh
# Synthetic local images only. --controls checks the safety cases separately.
set -euo pipefail
cd "$(dirname "$0")/.."
out=tmp/grid-han
mkdir -p "$out"
python3 tests/grid-han.py
swiftc -j 2 -swift-version 5 物理板书.swiftpm/Core/*.swift tests/grid-han.swift -o "$out/run"
"$out/run" "$@" > "$out/results.tsv"
python3 - "$out/results.tsv" <<'PY'
import csv,collections,sys
results=collections.defaultdict(lambda:[0,0,0,0])
with open(sys.argv[1]) as f:
    for r in csv.DictReader(f,delimiter='\t'):
        row=results[r['mode'],r['group']]
        row[0]+=int(r['accuracy'])
        row[1]+=int(r['total'])
        row[2]+=r['observed']==r['text']
        row[3]+=1
for key,(right,total,exact,count) in sorted(results.items()):
    print(*key,'characters',right,'/',total,'exact pages',exact,'/',count)
print('PASS horizontal and vertical ordinals, original frames, locks, gaps, deferred strokes and math controls')
PY

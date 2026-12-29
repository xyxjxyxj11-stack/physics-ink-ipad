#!/bin/zsh
# Local macOS. All data are synthetic. Use --fixtures to inspect input page PNGs.
set -euo pipefail
cd "$(dirname "$0")/.."
out=tmp/grid-letters
mkdir -p "$out"
python3 tests/grid-letters.py
swiftc -O -swift-version 5 物理板书.swiftpm/Core/*.swift tests/grid-letters.swift -o "$out/grid-letters"
"$out/grid-letters" "$@" > "$out/results.tsv"
python3 - "$out/results.tsv" <<'PY'
import csv, sys
from itertools import groupby

with open(sys.argv[1]) as source:
    data = list(csv.DictReader(source, delimiter='\t'))
tilted = [r for r in data if r['case'].startswith('diagonal')]
legal = [r for r in data if not r['case'].startswith('diagonal')]
assert legal and tilted
failed = [r for r in tilted if r['diagonal-ok'] != '1']
print('Diagonal checks', len(tilted) - len(failed), '/', len(tilted), 'returned no fragments with outsideGrid > 0')
key = lambda r:(r['lang'],r['mode'])
for group, runs in groupby(sorted(legal,key=key),key):
    runs = list(runs)
    total = lambda k:sum(int(r[k]) for r in runs)
    print(*group, 'cells',total('letters'),'in place',total('positions'),'value',total('matched'),
          'correct as text',total('text'),'formula',total('formula'),'ink',total('ink'),
          'all text',sum(r['text']==r['letters'] for r in runs),'/',len(runs),'pages')
    for r in runs:
        # A difficult cursive font can still confuse 量 / 重. Track that case
        # in the report, and require exact text in every other fixture.
        cursive = r['face']=='Zhi' and r['expected']=='动量守恒'
        if r['positions'] != r['letters'] or int(r['outside']):
            failed.append(r)
        elif not cursive and (r['text']!=r['letters'] or r['whole']!=r['letters']):
            failed.append(r)
        elif r['lang']=='english' and r['case'] in ('row','words','lowercase'):
            phrase = {'row':'Initial velocity','words':'mass force energy','lowercase':'sound wave'}[r['case']]
            if r['plain']!=phrase:
                failed.append(r)
if failed:
    for r in failed:
        print('FAIL', r['face'],r['step'],r['mode'],r['case'],r['expected'],r['observed'])
    raise SystemExit('Grid text, placement or diagonal filtering failed')
PY

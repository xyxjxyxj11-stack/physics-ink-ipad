#!/bin/zsh
# Local macOS harness. Uses the same CoreML assets and paths as the production app.
# Test pages are all generated; no personal notes are read.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp/column
python3 tests/column-probe.py
swiftc -O -swift-version 5 物理板书.swiftpm/Core/*.swift tests/column-probe.swift -o tmp/column/probe
tmp/column/probe "$@" >tmp/column/results.tsv
python3 - <<'PY'
from pathlib import Path
import csv
with Path('tmp/column/results.tsv').open() as source:
    entries=list(csv.DictReader(source,delimiter='\t'))
cases=[e for e in entries if not e['case'].startswith('diagonal-')]
diagonal=[e for e in entries if e['case'].startswith('diagonal-')]
errors=[e['case'] for e in diagonal if int(e['wrong-way']) or not int(e['ink'])]
print('diagonal',len(diagonal),'cases,',len(errors),'unwanted conversions')
assert cases
assert diagonal
fail=errors
for direction in ('vertical','horizontal'):
    selected=[c for c in cases if ('-horizontal' in c['case'])==(direction=='horizontal')]
    correct=sum(int(c['exact-position']) for c in selected)
    held=sum(int(c['ink'])>0 for c in selected)
    bad=sum(int(c['wrong-way']) for c in selected)
    print(direction,len(selected),'cases,',correct,'exact with positions,',held,'containing retained ink,',bad,'orientation errors')
    for c in selected:
        if int(c['wrong-way']) or (not c['case'].startswith('Zhi-') and c['grouped']!='1'):
            fail.append(c['case']+' '+c['recognized'])
        elif direction=='vertical' and not int(c['ink']) and not int(c['exact-position']):
            fail.append(c['case']+' unexpected conversion: '+c['recognized'])
if fail:raise SystemExit('Unexpected column regression: '+str(fail))
PY

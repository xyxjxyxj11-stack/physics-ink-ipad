#!/bin/zsh
# Local, synthetic handwriting through PageEngine.parse and CharacterLayout.glyphs.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 0 || ($# == 1 && "$1" == --extended) ]] || { print -u2 "Usage: $0 [--extended]";exit 2; }
out="${NUMBER_COLUMN_OUT:-tmp/free-number-column}"
core="${NUMBER_COLUMN_CORE:-物理板书.swiftpm/Core}"
mkdir -p "$out"
swiftc -j 2 -O -whole-module-optimization -num-threads 2 -swift-version 5 \
    "$core"/*.swift tests/greek-fixture.swift tests/greek-pen.swift \
    tests/free-number-column.swift -o "$out/run"
"$out/run" >"$out/results.tsv"
python3 - "$out" "${NUMBER_COLUMN_BASELINE:-}" <<'PY'
import csv,sys
from pathlib import Path

def load(folder):
    with (Path(folder)/'results.tsv').open(encoding='utf-8') as f:
        rows = list(csv.DictReader(f, delimiter='\t', quoting=csv.QUOTE_NONE))
    data = {(r['face'],r['style'],r['cap'],r['group'],r['target']):r for r in rows}
    assert len(data) == len(rows) == 495
    return data

data = load(sys.argv[1])
numbers = [r for r in data.values() if r['group']=='number']
controls = [r for r in data.values() if r['group']=='control']
assert len(numbers) == 216 and len(controls) == 279
for cap in ('22','42','68','all'):
    rows = [r for r in numbers if cap=='all' or r['cap']==cap]
    placed = sum(r['placed']=='1' for r in rows)
    grouped = sum(r['vertical']=='1' for r in rows)
    wrong = sum(r['wrongway']=='1' for r in rows)
    held = sum(int(r['ink'])>0 for r in rows)
    print(cap,len(rows),'columns,',placed,'exact with positions,',grouped,'exact as vertical,',
          wrong,'wrong orientation,',held,'with ink')
assert all(r['placed']=='1' for r in numbers if r['vertical']=='1')
if sys.argv[2]:
    base = load(sys.argv[2])
    assert data.keys()==base.keys()
    changed = [k for k,r in data.items() if r['group']=='control' and r!=base[k]]
    lost = [k for k,r in data.items() if r['group']=='number' and
            (r['placed']<base[k]['placed'] or r['wrongway']>base[k]['wrongway'])]
    print(len(changed),'changed controls,',len(lost),'regressions')
    assert not changed,changed[:10]
    assert not lost,lost[:10]
    assert all(r['wrongway']=='0' for r in numbers)
PY
if [[ $# == 1 ]]; then
    for mode in ovals tight; do "$out/run" "--$mode" >"$out/$mode.tsv"; done
    python3 - "$out" <<'PY'
import csv,sys
from pathlib import Path
for mode in ('ovals','tight'):
    with (Path(sys.argv[1])/(mode+'.tsv')).open() as f:
        rows=list(csv.DictReader(f,delimiter='\t',quoting=csv.QUOTE_NONE))
    mistaken=[r for r in rows if set(r['target']) & set('Oo') and r['trace'].startswith('↓') and r['trace'][1:].isdigit()]
    flagged=[r for r in mistaken if int(r['checks'])>0]
    unflagged=[r for r in mistaken if r['checks']=='0' and r['style']=='straight']
    print(mode,len(rows),'samples,',len(mistaken),'O/o read as digits,',len(flagged),'with review,',len(unflagged),'unflagged at original width')
    if mode=='ovals':assert not unflagged
PY
fi

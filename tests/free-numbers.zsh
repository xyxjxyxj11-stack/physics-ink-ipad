#!/bin/zsh
# No grid. Compare only with runs built from the identical free handwriting fixtures.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${FREE_NUMBERS_OUT:-tmp/free-numbers}"
mkdir -p "$out"
swiftc -j 2 -O -whole-module-optimization -num-threads 2 -swift-version 5 \
    物理板书.swiftpm/Core/*.swift tests/greek-fixture.swift tests/greek-pen.swift \
    tests/free-numbers.swift -o "$out/run"
"$out/run" > "$out/main.tsv"
"$out/run" --holdout > "$out/extra.tsv"
"$out/run" --stress > "$out/stress.tsv"
python3 - "$out" "${FREE_NUMBERS_BASELINE:-}" <<'PY'
import csv
import sys
from pathlib import Path

def load(folder, name):
    with (Path(folder) / (name+'.tsv')).open(encoding='utf-8') as f:
        rows = list(csv.DictReader(f, delimiter='\t', quoting=csv.QUOTE_NONE))
    data = {(r['face'],r['style'],r['cap'],r['group'],r['target']): r for r in rows}
    assert len(rows) == len(data), 'duplicate case'
    return data

for name, size in [('main',300),('extra',300),('stress',420)]:
    data = load(sys.argv[1],name)
    assert len(data) == size, (name,len(data))
    for group in ('integer','decimal','unit'):
        rows = [r for r in data.values() if r['group']==group]
        count = len(rows)
        content = sum(r['got']==r['target'].replace(' ','') for r in rows)
        exact = sum(r['plain']==r['target'] for r in rows)
        frames = sum(r['frame']=='yes' for r in rows)
        print(name,group,f'content {content}/{count}, exact copy {exact}/{count}, frame {frames}/{count}')
        assert frames==count
    raised = [r for r in data.values() if '·' in r['target']]
    faithful = sum(r['plain']==r['target'] for r in raised)
    print(name,'middle dots as written',faithful,'/',len(raised))
    assert len(raised)==12 and faithful >= (11 if name=='extra' else 12)
    assert all('·' not in r['plain'] for r in data.values() if r['group']=='decimal')
    if sys.argv[2]:
        before = load(sys.argv[2],name)
        assert before.keys() == data.keys()
        changed,regressions=[],[]
        for k, r in data.items():
            old = before[k]
            if r['group']=='control':
                # Allow only an exact restoration of the original middle dot.
                if '·' in r['target'] and r['plain']==r['target'] and r['kind']==old['kind']:
                    assert r['frame']=='yes'
                    continue
                if (old['plain'],old['kind']) != (r['plain'],r['kind']):
                    changed.append((k,old['plain'],r['plain']))
            elif (old['plain']==r['target'] and r['plain']!=r['target']) or (
                    old['got']==r['target'].replace(' ','') and old['got']!=r['got']):
                regressions.append((k,old['plain'],r['plain']))
        print(name,len(changed),'changed controls,',len(regressions),'numeric regressions')
        assert not regressions,regressions[:10]
        assert not changed,changed[:10]
PY

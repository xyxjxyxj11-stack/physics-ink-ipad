#!/bin/zsh
# Synthetic inputs only. Run on macOS in a checkout with the bundled models.
# GRID_NUMBERS_BASELINE may name a prior output directory for a paired comparison.
set -euo pipefail
cd "$(dirname "$0")/.."
out=${GRID_NUMBERS_OUT:-tmp/grid-numbers}
mkdir -p "$out"
swiftc -j 2 -O -whole-module-optimization -num-threads 2 -swift-version 5 \
    物理板书.swiftpm/Core/*.swift tests/greek-fixture.swift tests/greek-pen.swift \
    tests/grid-numbers.swift -o "$out/run"
"$out/run" > "$out/numbers.tsv"
"$out/run" --holdout > "$out/holdout.tsv"
python3 - "$out" "${GRID_NUMBERS_BASELINE:-}" <<'PY'
import csv
import sys
from pathlib import Path

def read(root, name):
    with (Path(root) / name).open(encoding='utf-8') as source:
        rows = list(csv.DictReader(source, delimiter='\t', quoting=csv.QUOTE_NONE))
    by_key = {(r['face'], r['step'], r['mode'], r['group'], r['target']): r for r in rows}
    assert len(rows) == len(by_key), 'duplicate case'
    return by_key

for name, count in [('numbers.tsv', 1560), ('holdout.tsv', 888)]:
    data = read(sys.argv[1], name)
    assert len(data) == count, (name, len(data))
    for group in ('integer', 'decimal'):
        rows = [r for r in data.values() if r['group'] == group]
        exact = sum(r['target'] == r['got'] and r['outside'] == '0' for r in rows)
        correct = sum(int(r['matched']) for r in rows)
        total = sum(int(r['total']) for r in rows)
        print(name, group, f'whole {exact}/{len(rows)}, characters {correct}/{total}')
    controls = [r for r in data.values() if r['group'] == 'control']
    if sys.argv[2]:
        before = read(sys.argv[2], name)
        assert data.keys() == before.keys(), 'different fixtures'
        regressions = []
        for key, r in data.items():
            old = before[key]
            if r['group'] == 'control':
                fail = any(r[k] != old[k] for k in ('got', 'plain', 'outside'))
            else:
                fail = int(r['matched']) < int(old['matched']) or int(r['outside']) > int(old['outside'])
            if fail:
                regressions.append((key, old['plain'], r['plain']))
        assert not regressions, regressions[:20]
        print(name, len(controls), 'controls unchanged')
    if name == 'numbers.tsv':
        # Preserve operators and reject multiple decimal points. A review flag
        # on an otherwise ambiguous glyph is acceptable.
        for r in data.values():
            if r['target'] in ('F=ma','2+3','3.14','9.81','12.50','2.5'):
                assert r['got'] == r['target'], r
            if r['target'] == '2·3':
                assert r['got'] != '2.3', r
PY

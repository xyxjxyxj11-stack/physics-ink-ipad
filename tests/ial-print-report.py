"""Summarize accuracy by source, font size and mode without conflating handwriting or print."""
import csv
import sys
from pathlib import Path

with Path(sys.argv[1]).open(encoding='utf-8') as source:
    data = list(csv.DictReader(source, delimiter='\t'))
sizes = sorted({row['size'] for row in data}, key=int)
if sizes not in (['26', '31', '40'], ['26', '31', '33', '40']):
    raise SystemExit('Incomplete or invalid run')
failures = []
for size in sizes:
    for prefix, count, label in [('U', 100, 'IAL'), ('X', 30, 'controls')]:
        for assist in ('yes', 'no'):
            rows = [r for r in data if r['size'] == size and r['id'].startswith(prefix) and r['assist'] == assist]
            if len(rows) != count or len({r['id'] for r in rows}) != count:
                raise SystemExit('Incomplete or duplicate measurements')
            missed = [r for r in rows if r['match'] != '1']
            print(size + 'px', label, 'assistance=' + assist, 'exact', count-len(missed), '/', count,
                  'review', sum(r['flag'] != '0' for r in rows),
                  'unflagged differences', sum(r['flag'] == '0' for r in missed))
            if assist == 'yes':
                for r in missed:
                    print(' ', r['id'], r['truth'], '->', r['value'], r['note'])
                if size != '33' and missed:
                    failures.extend(r['id'] + '-' + size for r in missed)
if failures:
    raise SystemExit('Review differences at reference sizes: ' + ', '.join(failures))

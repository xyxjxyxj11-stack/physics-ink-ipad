"""Tabulate strict recognition checks on synthetic pen paths."""
from pathlib import Path
from collections import Counter
import csv,sys
out=Path('tmp/handmath')
if '--custom' in sys.argv:out=out/'custom'
elif '--ial' in sys.argv:out=out/'ial'
def records(name):
    with (out/name).open() as source:return list(csv.DictReader(source,delimiter='\t'))
rows=records('engine.tsv')
print(len(rows),'synthetic inputs,',sum(int(r['match']) for r in rows),'strict matches,',
      sum(int(r['bands'])>1 for r in rows),'split rows,',sum(int(r['items'])>1 for r in rows),'split regions')
for style in ('normal','sloped','small'):
    part=[r for r in rows if r['name'].endswith('-'+style)]
    print(style,sum(int(r['match']) for r in part),'/',len(part))
if '--sweep' in sys.argv:
    candidates=records('candidates.tsv')
    print('Single-variant math-only strict matches:',dict(Counter(r['variant'] for r in candidates if r['match']=='1')))
    print('At least one exact candidate (upper bound only):',len({r['name'] for r in candidates if r['match']=='1'}))

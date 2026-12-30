"""Report exact English pages, and compare every negative control to a saved baseline."""
from pathlib import Path
import csv
import sys

def read(file):
    rows = list(csv.DictReader(Path(file).open(), delimiter='\t'))
    if not rows or any(not r['forms'] or not r['hints'] for r in rows):
        raise SystemExit('Missing or incomplete recognition output')
    return rows

def control(r):
    return r['set'] == 'math' or r['input'] in {'F-ma','0.5','A-A','T-A'}

def key(r):
    return tuple(r[f] for f in ('face','step','mode','dir','set','input'))

def report(rows):
    for family in ('words','strokes','vertical','pen'):
        for mode in ('auto','english'):
            group=[r for r in rows if r['set']==family and r['mode']==mode and not control(r)]
            if not group: continue
            cells=sum(int(r['text']) for r in group)
            total=sum(int(r['count']) for r in group)
            exact=sum(r['exact']=='1' for r in group)
            print(f'{mode:7} {family:8} {exact}/{len(group)} exact, {cells}/{total} text cells')
    text=[r for r in rows if not control(r)]
    print('All text',sum(r['exact']=='1' for r in text),'/',len(text),'pages,',
          sum(int(r['text']) for r in text),'/',sum(int(r['count']) for r in text),'cells')
    for token in sorted({r['input'] for r in text}):
        selected=[r for r in text if r['input']==token]
        print(token,sum(r['exact']=='1' for r in selected),'/',len(selected),
              sorted({r['output'] for r in selected if r['exact']!='1'}))

rows=read(sys.argv[1])
report(rows)
if len(sys.argv)==3:
    old=read(sys.argv[2])
    if list(map(key,rows)) != list(map(key,old)):
        raise SystemExit('Mismatched fixtures')
    changed=regressed=structural=hinted=0
    for a,b in zip(old,rows):
        if control(a):
            if any(a[f]!=b[f] for f in ('forms','output','hints','text','count','skip')):
                changed+=1
                layout=any(a[f]!=b[f] for f in ('forms','count','skip'))
                structural+=int(layout)
                hint=a['hints']!=b['hints']
                hinted+=int(hint)
                kind='hint' if hint else 'layout' if layout else 'value'
                print('Changed control',kind,key(a),a['output'],'->',b['output'])
        elif a['exact']>b['exact'] or int(a['text'])>int(b['text']):
            regressed+=1
            print('Text regression',key(a),a['output'],'->',b['output'])
    print('Changed controls',changed,'/',sum(control(r) for r in rows),'text regressions',regressed)
    print('Of changed controls, different text hints',hinted,'different cell types or coverage',structural)
    if changed or regressed: raise SystemExit(1)

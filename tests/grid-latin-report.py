"""Compare relation letters and digits by cell and by distinct expression."""
import collections
import csv
from pathlib import Path
import sys

rows=list(csv.DictReader(Path(sys.argv[1]).open(), delimiter='\t'))
if not rows or any(x.get('prior') not in ('0','1') for x in rows):
    raise SystemExit("Incomplete probe output")

def group(data,*columns):
    groups=collections.defaultdict(list)
    for x in data:
        groups[tuple(x[k] for k in columns)].append(x)
    return groups

bad=[]
for key,items in group(rows,'mode','group').items():
    def count(col):
        return sum(x['ch']==x[col] for x in items)
    print(*key,'text',count('text'),'math',count('math'),'before',count('old'),'after',count('answer'),'total',len(items))
    updates=[x for x in items if x['old']!=x['answer']]
    print('  changed',dict(collections.Counter((x['ch'],x['old'],x['answer']) for x in updates)))
    for x in updates:
        if x['prior']=='1' or x['old'].startswith('\\') or x['old'].isdigit():
            bad.append(x)
        elif x['matched']=='0':
            print('  unresolved',x['face'],x['style'],x['equation'],x['ch'],x['old'],'->',x['answer'])

for (mode,),data in group(rows,'mode').items():
    distinct=group(data,'equation','face','style')
    def describe(name,groups):
        def total(col):
            return sum(all(row[col]=='1' for row in g) for g in groups)
        print(mode,name,total('prior'),'->',total('matched'),'/',len(groups))
    describe('distinct variable runs',list(distinct.values()))
    for name in ['F=ma','p=mv','W=mg','F=kx','P=Fv','F=qE','P=mv','F=kX','Q=CV','P=IV','E=Pt','v=u+at','s=vt','a=bc','t=xy']:
        groups=[g for k,g in distinct.items() if k[0]==name]
        if groups:describe(name,groups)

if bad:
    for x in bad: print('REGRESSION',x)
    raise SystemExit('Changed a correct cell, a recognized Greek command or a number')

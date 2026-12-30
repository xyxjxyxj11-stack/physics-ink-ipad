#!/bin/zsh
# Runs only local Catalyst executables in independent, disposable homes.
# Usage: tools/response-bench.zsh [--baseline ipad-b14|ipad-b13|ipad-b12|ipad-b11|ipad-b10|ipad-b9|ipad-b6|ipad-b5] [--target both|working] [--rounds 20]
# Use --fractions with ipad-b10 for ratios, ipad-b11 through ipad-b14 for entire equations.
# --target working also compares against the last compatible local baseline.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - "$@" <<'PY'
import argparse, hashlib, json, math, os, plistlib, re, shutil, statistics, subprocess as sp, tempfile
from pathlib import Path

parser=argparse.ArgumentParser()
parser.add_argument('--baseline',choices=('ipad-b14','ipad-b13','ipad-b12','ipad-b11','ipad-b10','ipad-b9','ipad-b6','ipad-b5'))
parser.add_argument('--target',choices=('both','ipad-b14','ipad-b13','ipad-b12','ipad-b11','ipad-b10','ipad-b9','ipad-b6','ipad-b5','working'),default='both')
parser.add_argument('--rounds',type=int,default=20)
parser.add_argument('--fractions',action='store_true')
args=parser.parse_args()
if not 1<=args.rounds<=100:parser.error('choose 1 to 100 rounds')
sdk=Path(os.environ['SDK_PATH'])
lib=sdk/'System/iOSSupport'
project=Path('物理板书.swiftpm')
out=Path('tmp/response-bench')
if out.is_symlink() or out.parent.is_symlink():raise RuntimeError('Unexpected symlink in output path')
if args.fractions:
    out=out/('equations' if any(tag in ('ipad-b11','ipad-b12','ipad-b13','ipad-b14') for tag in (args.baseline,args.target)) else 'fractions')
    if out.is_symlink():raise RuntimeError('Unexpected symlink in fraction output path')
out.mkdir(exist_ok=True,parents=True)
probe=Path('tests/response-bench.swift').read_bytes()
runnerHash=hashlib.sha256(Path('tools/response-bench.zsh').read_bytes()).hexdigest()
tag=args.baseline or (args.target if args.target.startswith('ipad-') else 'ipad-b10' if args.fractions else 'ipad-b6')
if args.fractions:
    if tag not in ('ipad-b10','ipad-b11','ipad-b12','ipad-b13','ipad-b14'):parser.error('Fraction benchmarks require ipad-b10 through ipad-b14')
    probe+=b'\n'+Path('tests/formula-pencil.swift').read_bytes()
if args.target.startswith('ipad-') and args.target!=tag:parser.error('Conflicting baseline and target')
commit=sp.check_output(['git','rev-parse','--verify',tag+'^{commit}'],text=True).strip()
appfiles=['Paper.swift','PenFixture.swift','LockedInk.swift','BoardSession.swift']
support='try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)'
pause='try await Task.sleep(nanoseconds:UInt64(delay*1_000_000_000))'
# Each clock pair surrounds the real function. Nested spans overlap. A bypassed
# function has zero calls and is never credited with an infinite speedup.
timers={
 'Paper.swift':{'snapshot':'func snapshot','show':'func show(','masks':'func updateMasks',
                'pencilRaster':'func inkImage(','overlayImage':'func image(',
                'updateTiles':'func refreshTiles(','patchInk':'func patchSnapshot('},
 'BoardSession.swift':{'present':'func present'},
 'LockedInk.swift':{'strokes':'init(drawing:PKDrawing','remaining':'func remaining','merge':'func merge','accept':'func accept','lockSave':'func save'},
 'CellGrid.swift':{'scan':'func scan'},
 'PageEngine.swift':{'parseCells':'func parseCells','parseLines':'func parse('},
 'Recognition.swift':{'textReader':'func read(_ ink:Gray)','mathReader':'func read(_ ink:Gray,',
                      'textPrediction':'func predict(_ ink:Gray)','mathPrediction':'func predict(_ ink:Gray,'},
 'InkRenderer.swift':{'render':'func render','webReady':'func ready','proofRGB':'func raster','proofGray':'func proof('},
 'InkImage.swift':{'gray':'init(image: CGImage','grayInk':'init(blackInk image:CGImage'},
}
def instrument(name,body,root,clocked):
    if name=='InkRenderer.swift' and body.count(support)!=1:raise RuntimeError('Cannot isolate application support')
    body=body.replace(support,root).replace('URL.documentsDirectory',root)
    body=body.replace('UserDefaults.standard','ProbePreferences.shared')
    if any(x in body for x in ('.applicationSupportDirectory','.documentDirectory','.documentsDirectory','UserDefaults.standard','.cachesDirectory')):
        raise RuntimeError('Unexpected storage access in '+name)
    if name=='BoardSession.swift':
        if body.count(pause)!=1:raise RuntimeError('Review debounce override before timing this version')
        body=body.replace(pause,'_ = delay /* Test only: exclude the intentional pen-up delay. */')
        body+='\nextension BoardSession { func benchWait() async { await job?.value } }\n'
    if name=='Recognition.swift':
        # Adding defer to a single-expression wrapper requires an explicit return.
        body=re.sub(r'(?m)^([ \t]*)try cache\.lookup\(ink',r'\1return try cache.lookup(ink',body)
    for metric,prefix in timers.get(name,{}).items():
        signature=r'(?m)^([ \t]*(?:(?:private|mutating|static|nonisolated|public|internal)\s+)*'+re.escape(prefix)+r'[^\n{]*\{)'
        if len(re.findall(signature,body))!=1:continue
        body=re.sub(signature,lambda m:m.group()+'\n        let benchStart=BenchTrace.now(); defer { BenchTrace.record("'+metric+'",benchStart) }\n',body)
        clocked.append(metric)
    if name=='InkRenderer.swift':
        for metric,prefix in (('webLayout','let value=try await web.callAsyncJavaScript("return await layoutInk('),
                              ('webPDF','let pdf=try await web.pdf(')):
            tail=r'[^\n]*\n?[^\n]*contentWorld:\.page\)' if metric=='webLayout' else r'[^\n]+\)'
            signature=r'(?m)^([ \t]*'+re.escape(prefix)+tail+r')$'
            if len(re.findall(signature,body))!=1:continue
            body=re.sub(signature,lambda m:'        let '+metric+'Start=BenchTrace.now()\n'+m.group()+
                        '\n        BenchTrace.record("'+metric+'",'+metric+'Start)',body)
            clocked.append(metric)
    return body

def stats(values):
    a=sorted(values)
    return dict(n=len(a),p50=statistics.median(a),p95=a[math.ceil(len(a)*.95)-1],min=a[0],max=a[-1])
def summarize(rows):
    scenarios={}
    for scenario in sorted({r['name'] for r in rows}):
        group=[r for r in rows if r['name']==scenario]
        metrics=sorted(set().union(*(r['ms'] for r in group)))
        scenarios[scenario]={k:stats([r['ms'].get(k,0) for r in group]) for k in metrics}
    return scenarios
def predictions(data):
    # In b5 the entire uncached computation lives directly inside read().
    # Newer builds split the actual prediction into a separate method.
    scenarios={}
    for row in data['samples']:
        calls=row['calls']
        result=scenarios.setdefault(row['name'],{})
        for kind in ('math','text'):
            reader=kind+'Reader'
            predictor=kind+'Prediction'
            if reader not in data['clocked']:continue
            if predictor not in data['clocked'] and data['target']!='ipad-b5':continue
            count=calls.get(predictor if predictor in data['clocked'] else reader,0)
            r=result.setdefault(kind,dict(reads=0,predictions=0,roundsWithPrediction=0))
            r['reads']+=calls.get(reader,0)
            r['predictions']+=count
            if count:r['roundsWithPrediction']+=1
    return scenarios
def save(name,data):
    target=out/name
    if target.is_symlink():raise RuntimeError('Unexpected output link')
    with tempfile.NamedTemporaryFile(mode='w',dir=out,delete=False) as f:
        f.write(data)
    os.replace(f.name,target)
def bench(src,label,base,work):
    print('Building and measuring',label,'…',flush=True)
    temp=work/label
    contents=temp/'ResponseBench.app/Contents'
    exe=contents/'MacOS/ResponseBench'
    exe.parent.mkdir(parents=True)
    dataRoot=temp/'Home'
    dataRoot.mkdir()
    resources=src/'Assets'
    if resources.is_symlink() or any(f.is_symlink() for f in resources.rglob('*')):raise RuntimeError('Asset symlink refused')
    copied=contents/'Resources/Assets'
    shutil.copytree(resources,copied)
    assetHash=hashlib.sha256()
    for asset in sorted(copied.rglob('*')):
        if asset.is_file():
            assetHash.update(str(asset.relative_to(copied)).encode())
            assetHash.update(hashlib.sha256(asset.read_bytes()).digest())
    info=dict(CFBundleName='ResponseBench',CFBundleIdentifier='com.lzy.PhysicsInk.ResponseBench',
        CFBundleExecutable=exe.name,CFBundlePackageType='APPL',CFBundleVersion='bench',LSBackgroundOnly=True)
    (contents/'Info.plist').write_bytes(plistlib.dumps(info))
    files=[]
    root='URL(fileURLWithPath:'+json.dumps(str(dataRoot),ensure_ascii=False)+',isDirectory:true)'
    digest=hashlib.sha256()
    clocked=[]
    # Use precisely the same fixture (from the tag), including on a modified tree.
    sources=sorted((src/'Core').glob('*.swift'))+[(base if n=='PenFixture.swift' else src)/'App'/n for n in appfiles]
    for path in sources:
        if path.is_symlink():raise RuntimeError('Unexpected link')
        dest=temp/path.name
        body=path.read_text()
        digest.update(path.name.encode()+body.encode())
        dest.write_text(instrument(path.name,body,root,clocked))
        files.append(dest)
    test=temp/'response-bench.swift'
    test.write_bytes(probe)
    sp.run(['xcrun','--sdk','macosx','swiftc','-swift-version','5','-O','-whole-module-optimization','-parse-as-library',
        *(['-DFRACTION_RESPONSE'] if args.fractions else []),
        *(['-DEQUATION_RESPONSE'] if args.fractions and tag in ('ipad-b11','ipad-b12','ipad-b13','ipad-b14') else []),
        '-module-name','ResponseBench','-target','arm64-apple-ios18.0-macabi','-sdk',sdk,
        '-I',lib/'usr/include','-F',lib/'System/Library/Frameworks','-L',lib/'usr/lib',
        '-o',exe,*files,test],check=True)
    env=dict(os.environ,TMPDIR=str(dataRoot)+'/',HOME=str(dataRoot),CFFIXED_USER_HOME=str(dataRoot),
             RESPONSE_BENCH_ROOT=str(dataRoot),RESPONSE_BENCH_ROUNDS=str(args.rounds))
    sp.run([exe],env=env,timeout=120+args.rounds*60,check=True)
    data=json.loads((dataRoot/'response.json').read_text())
    data.update(target=label,baselineCommit=commit,rounds=args.rounds,sourceHash=digest.hexdigest(),
        fixtureHash=hashlib.sha256((base/'App/PenFixture.swift').read_bytes()+probe).hexdigest(),
        runnerHash=runnerHash,assetHash=assetHash.hexdigest(),sdk=sdk.name,
        clocked=sorted(clocked),platform='macCatalyst arm64 -O -whole-module-optimization',summary=summarize(data['samples']))
    data['modelCalls']=predictions(data)
    save(label+'.json',json.dumps(data,ensure_ascii=False,sort_keys=True,indent=2)+'\n')
    return data

def report(data,quiet=False):
    labels=list(data)
    rounds=next(iter(data.values()))['rounds']
    header=['| Scenario | Span | '+' | '.join(k+' p50 / p95' for k in labels)+' | p50 ratio |','|---|---|'+'---:|'*len(labels)+'---:|']
    lines=['# Apple Silicon Mac Catalyst, warm timings in milliseconds','',
           str(rounds)+' measured rounds. One warm-up round is saved separately and excluded from these statistics. Only the intentional pen-up pause is disabled. This is a synthetic Mac test, with no iPad display refresh or physical stylus timing.',
           'Total starts before the first delegate and synthetic drawing assignment. End starts immediately before the end-of-tool delegate. Both finish when the board task returns.',
           'Standalone snapshot repeats a request on the identical page immediately after recognition. The snapshot stage inside each writing scenario measures new ink. Standalone scan reuses the same bitmap.',
           'Three equations include handwritten E, F, a and equals signs. L zero is added then erased. Pitch 52, script width 1.95 or 2.5 points.' if args.fractions and tag in ('ipad-b11','ipad-b12','ipad-b13','ipad-b14') else
           'Three ratios share one page. The zero is added to L and erased separately. Pitch is 52 points and script width alternates between 1.95 and 2.5 points.' if args.fractions else
           'The v, mixed and freehand pages repeat the same ink. The varied v, 110-cell page and unmarked extra v vary subpixel placement each round. Marker tests retain the same 110 locks.',
           'Nested stages overlap. A missing stage can indicate a bypass or changed instrumentation. p95 uses nearest rank. Full samples, call counts and build digests are in JSON. Ratios divide the baseline median by the working median.','',
           *header]
    detail=[]
    for scenario in sorted(set().union(*(d['summary'] for d in data.values()))):
        groups=[d['summary'].get(scenario,{}) for d in data.values()]
        spans=sorted(set().union(*groups),key=lambda k:(k!='total',k!='end',k))
        for span in spans:
            values=[g.get(span) for g in groups]
            cells=['%.4f / %.4f'%(v['p50'],v['p95']) if v else '—' for v in values]
            ratio='%.3f×'%(values[0]['p50']/values[1]['p50']) if len(values)==2 and all(values) and values[1]['p50'] else '—'
            if span=='end' and scenario.endswith(('.scan','.snapshot')):continue
            dest=lines if span in ('end','total') else detail
            dest.append('| '+' | '.join([scenario,span]+cells+[ratio])+' |')
    lines.extend(['','## Functional checks',''])
    valid=True
    for label,d in data.items():
        first=d['warmup'][0]
        lines.append('- '+label+' first '+first['name']+' after five seconds on a blank page: %.2f ms (single observation, excluded).'%first['ms']['total'])
        issues=[r['name']+' '+str(r['issues']) for r in d['warmup']+d['samples'] if r['issues']]
        valid=valid and not issues
        lines.append('- '+label+' — '+str(len(d['samples']))+' measured samples, '+str(len(d['warmup']))+' warm-up samples, '+str(len(issues))+' with issues.')
        for row in sorted(set(issues)):lines.append('  - '+row)
    if len(labels)==2:
        a,b=data.values()
        if not compatible(a,b):raise RuntimeError('Incompatible measurement configuration')
        differences=[str(i)+' '+r['name'] for i,(r,t) in enumerate(zip(a['samples'],b['samples'])) if (r['name'],r['output'])!=(t['name'],t['output'])]
        if len(a['samples'])!=len(b['samples']):differences.append('different sample counts')
        lines.append('- Different glyphs / slots / positions across builds: '+str(len(differences)))
        if differences:lines.append('  - '+', '.join(differences));valid=False
    lines.extend(['','## Recognition work','',
            'Prediction attempts / reader calls across measured rounds. A model cache hit runs its reader wrapper only. The number in parentheses counts rounds with an attempted prediction.','',
            '| Scenario | Reader | '+' | '.join(labels)+' |','|---|---|'+'---:|'*len(labels)])
    for scenario in sorted(set().union(*(d['modelCalls'] for d in data.values()))):
        for kind in ('math','text'):
            values=[d['modelCalls'].get(scenario,{}).get(kind) for d in data.values()]
            if not any(v and v['reads'] for v in values):continue
            cells=['{predictions} / {reads} ({roundsWithPrediction})'.format(**v) if v else '—' for v in values]
            lines.append('| '+' | '.join([scenario,kind]+cells)+' |')
    save('comparison.md' if len(data)==2 else labels[0]+'.md','\n'.join(lines+['','## Nested timings','',*header,*detail])+'\n')
    if quiet:return
    print('\n'.join(line for line in lines if ' | total | ' in line or line.startswith('- ')))
    if not valid:raise SystemExit('Functional differences found. See the report for details.')

def compatible(a,b):
    return all(a.get(k)==b[k] for k in ('rounds','baselineCommit','fixtureHash','runnerHash','platform','sdk'))

with tempfile.TemporaryDirectory(prefix='Physics-Response-') as folder:
    work=Path(folder)
    base=work/project
    paths=[project/'Core',project/'Assets']+[project/'App'/n for n in appfiles]
    with sp.Popen(['git','archive','--format=tar',tag,'--',*paths],stdout=sp.PIPE) as archive:
        sp.run(['/usr/bin/tar','-xf','-','-C',work],stdin=archive.stdout,check=True)
        if archive.wait():raise RuntimeError('Could not archive '+tag)
    results={}
    if args.target in ('both',tag):
        results[tag]=bench(base,tag,base,work)
        report({tag:results[tag]},quiet=True)
    if args.target in ('both','working'):
        latest=bench(project,'working',base,work)
        report({'working':latest},quiet=True)
        prior=out/(tag+'.json')
        if args.target=='working' and not prior.is_symlink() and prior.is_file():
            saved=json.loads(prior.read_text())
            if compatible(saved,latest):
                print('Comparing to a previously measured',tag,'baseline.')
                results[tag]=saved
        results['working']=latest
    report(results)
PY

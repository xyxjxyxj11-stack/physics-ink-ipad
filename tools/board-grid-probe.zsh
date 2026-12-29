#!/bin/zsh
# Isolated Catalyst host for real PencilKit, local recognizers and PDF rendering.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - "$@" <<'PY'
import os, plistlib, shutil, subprocess, sys, tempfile
from pathlib import Path
sdk = Path(os.environ['SDK_PATH'])
lib = sdk/'System/iOSSupport'
src = Path('物理板书.swiftpm')
with tempfile.TemporaryDirectory(prefix='InkGrid-probe-') as folder:
    tmp = Path(folder)
    contents = tmp/'GridTest.app/Contents'
    exe = contents/'MacOS/GridTest'
    exe.parent.mkdir(parents=True)
    shutil.copytree(src/'Assets', contents/'Resources/Assets')
    info = dict(CFBundleName='InkGridTest',CFBundleIdentifier='com.lzy.PhysicsInk.GridTest',
        CFBundleExecutable=exe.name,CFBundlePackageType='APPL',CFBundleVersion='grid-test',LSBackgroundOnly=True)
    (contents/'Info.plist').write_bytes(plistlib.dumps(info))
    support = 'try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)'
    root = 'URL(fileURLWithPath:"'+folder+'",isDirectory:true)'
    files = []
    for source in sorted((src/'Core').glob('*.swift'))+[src/'App'/p for p in ('Paper.swift','PenFixture.swift','LockedInk.swift','BoardSession.swift')]:
        target = tmp/source.name
        text = source.read_text()
        if source.name=='InkRenderer.swift' and support not in text:
            raise RuntimeError('Cannot isolate application support')
        text = text.replace(support,root).replace('URL.documentsDirectory',root)
        text = text.replace('UserDefaults.standard','ProbePreferences.shared')
        if any(x in text for x in ('.applicationSupportDirectory','.documentDirectory','.documentsDirectory','UserDefaults.standard')):
            raise RuntimeError('Unexpected storage access in '+source.name)
        target.write_text(text)
        files.append(target)
    subprocess.run(['xcrun','--sdk','macosx','swiftc','-swift-version','5','-parse-as-library',
        '-module-name','BoardGridProbe','-target','arm64-apple-ios18.0-macabi','-sdk',sdk,
        '-I',lib/'usr/include','-F',lib/'System/Library/Frameworks','-L',lib/'usr/lib',
        '-o',exe,*files,'tests/board-grid.swift'],check=True)
    env = dict(os.environ,TMPDIR=folder+'/',HOME=folder,CFFIXED_USER_HOME=folder,GRID_PROBE_FOLDER=folder)
    run=subprocess.run([exe,*sys.argv[1:]],env=env,timeout=110)
    if run.returncode==0 and '--proof' in sys.argv:
        # Export only pairs from this run's isolated, deterministic pen fixture.
        out=Path('tmp/grid-proof')
        out.mkdir(exist_ok=True,parents=True)
        for name,box in [('symbols',(82,82,260,304)),('vertical',(60,180,140,264)),
                         ('colors',(80,86,192,88)),('partial',(80,86,192,88)),
                         ('removed',(80,86,192,88)),('marker',(80,86,192,88))]:
            for view in ('raw','clean'):
                base=name+'-'+view
                source=tmp/(base+'.pdf')
                if not source.exists():continue
                x,y,w,h=(n*3 for n in box)
                subprocess.run(['pdftoppm','-png','-r','216','-singlefile','-x',str(x),'-y',str(y),
                                '-W',str(w),'-H',str(h),source,out/base],check=True)
    sys.exit(run.returncode)
PY

#!/bin/zsh
# Isolated Catalyst test. --scan-only inspects synthetic handwriting with the two local
# readers. --lasso simulates native stroke translations. --proof exports the pair.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - "$@" <<'PY'
import os, plistlib, shutil, subprocess, sys, tempfile
from pathlib import Path
sdk = Path(os.environ['SDK_PATH'])
lib = sdk/'System/iOSSupport'
src = Path('物理板书.swiftpm')
scan = '--scan-only' in sys.argv
with tempfile.TemporaryDirectory(prefix='ScienceBoard-probe-') as folder:
    tmp = Path(folder)
    contents = tmp/'ScienceTest.app/Contents'
    exe = contents/'MacOS/ScienceTest'
    exe.parent.mkdir(parents=True)
    shutil.copytree(src/'Assets', contents/'Resources/Assets')
    info = dict(CFBundleName='ScienceBoardTest',CFBundleIdentifier='com.lzy.PhysicsInk.ScienceTest',
        CFBundleExecutable=exe.name,CFBundlePackageType='APPL',CFBundleVersion='test-science',LSBackgroundOnly=True)
    (contents/'Info.plist').write_bytes(plistlib.dumps(info))
    support = 'try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)'
    root = 'URL(fileURLWithPath:"'+folder+'",isDirectory:true)'
    files = []
    if scan:
        sources = [src/'Core'/p for p in ('InkImage.swift','Recognition.swift')]
    else:
        sources = sorted((src/'Core').glob('*.swift'))+[src/'App'/p for p in (
            'Paper.swift','PenFixture.swift','LockedInk.swift','BoardSession.swift','NotebookArchive.swift','DocumentExport.swift')]
    for source in sources:
        target = tmp/source.name
        text = source.read_text()
        if source.name=='InkRenderer.swift' and support not in text:
            raise RuntimeError('Cannot isolate application support')
        text = text.replace(support,root).replace('URL.documentsDirectory',root)
        text = text.replace('UserDefaults.standard','SciencePreferences.shared')
        if any(x in text for x in ('.applicationSupportDirectory','.documentDirectory','.documentsDirectory','UserDefaults.standard')):
            raise RuntimeError('Unexpected storage access in '+source.name)
        if source.name=='Paper.swift':
            text+='\n'+Path('tests/fraction-view.swift').read_text()
        if source.name=='BoardSession.swift':
            text+='\nextension BoardSession {var probeSpans:[PrintSpan] {printed?.composites ?? []}}\n'
        target.write_text(text)
        files.append(target)
    fixtures=['science-fixture.swift','science-board.swift']
    if not scan:
        fixtures.extend(['practice.swift','formula-pencil.swift'])
        if '--practice' in sys.argv:
            shutil.copyfile('tmp/practice/practice.pdf',tmp/'practice.pdf')
    for fixture in fixtures:
        shutil.copyfile(Path('tests')/fixture,tmp/fixture)
        files.append(tmp/fixture)
    args=['-DSCIENCE_SCAN_ONLY'] if scan else []
    subprocess.run(['xcrun','--sdk','macosx','swiftc','-swift-version','5','-parse-as-library',
        '-module-name','ScienceBoardProbe','-target','arm64-apple-ios18.0-macabi','-sdk',sdk,
        '-I',lib/'usr/include','-F',lib/'System/Library/Frameworks','-L',lib/'usr/lib',
        '-o',exe,*args,*files],check=True)
    env = dict(os.environ,TMPDIR=folder+'/',HOME=folder,CFFIXED_USER_HOME=folder,SCIENCE_PROBE_FOLDER=folder)
    if '--fonts' in sys.argv:
        from tools.font_wrap import unpack
        other = tmp/'LongCang-Regular.ttf'
        other.write_bytes(unpack((src/'Assets/Web/LongCang-Regular.woff').read_bytes()))
        env['BATCH_FONT'] = str(other)
    run=subprocess.run([exe,*sys.argv[1:]],env=env,timeout=135)
    if not scan and '--practice' in sys.argv and run.returncode==0:
        for name,header in [('practice.physicsink',b'PHYINK'),('practice-raw.pdf',b'%PDF-'),('practice-print.pdf',b'%PDF-')]:
            path=tmp/name
            dest=Path('tmp/practice')/name
            if dest.parent.is_symlink() or dest.is_symlink() or not path.read_bytes().startswith(header):
                raise RuntimeError('Cannot copy the practice sheet')
            shutil.copyfile(path,dest)
    if not scan and '--fonts' in sys.argv:
        out=Path('tmp/font-proof')
        if out.is_symlink() or out.parent.is_symlink():raise RuntimeError('Unexpected font directory link')
        out.mkdir(exist_ok=True,parents=True)
        for name in ['font-'+letter+'.pdf' for letter in 'ABCDEFGHIJKL']+['personal.pdf']+['han-'+letter+'.pdf' for letter in 'ZLMCQSD']:
            path=tmp/name
            target=out/name
            if target.is_symlink() or path.is_symlink():raise RuntimeError('Unexpected font file link')
            if path.is_file() and path.read_bytes().startswith(b'%PDF-'):shutil.copyfile(path,target)
            elif run.returncode==0:raise RuntimeError('Missing font sheet')
    elif not scan and '--proof' in sys.argv:
        prefix = 'local-' if '--local' in sys.argv else 'science-lasso-' if '--lasso' in sys.argv else 'science-'
        if '--equations' in sys.argv:
            prefix = 'equation-pdf-' if '--pdf' in sys.argv else 'equation-'
        elif '--fractions' in sys.argv:
            prefix = 'fraction-pdf-' if '--pdf' in sys.argv else 'fraction-'
        paired = [tmp/(prefix+state+'.pdf') for state in ('raw','clean')]
        if all(p.is_file() and not p.is_symlink() and p.read_bytes().startswith(b'%PDF-') for p in paired):
            out=Path('tmp/science-proof')
            if out.is_symlink() or out.parent.is_symlink():raise RuntimeError('Unexpected proof directory link')
            out.mkdir(exist_ok=True,parents=True)
            for path in paired:
                target=out/path.name
                if target.is_symlink():raise RuntimeError('Unexpected proof file link')
                shutil.copyfile(path,target)
                print('PDF',target)
        elif run.returncode==0:raise RuntimeError('Missing proof pair')
    sys.exit(run.returncode)
PY

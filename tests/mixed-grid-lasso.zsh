#!/bin/zsh
# Offline Catalyst regression. The board, preferences and documents live only
# inside the temporary host. Tests can inspect private layers in the test copy.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/nice -n 10 /usr/bin/python3 - <<'PY'
import os, plistlib, shutil, subprocess, tempfile
from pathlib import Path
sdk=Path(os.environ['SDK_PATH'])
lib=sdk/'System/iOSSupport'
src=Path('物理板书.swiftpm')
with tempfile.TemporaryDirectory(prefix='Ink-GridLasso-') as folder:
    tmp=Path(folder)
    contents=tmp/'GridLassoProbe.app/Contents'
    exe=contents/'MacOS/GridLassoProbe'
    exe.parent.mkdir(parents=True)
    shutil.copytree(src/'Assets',contents/'Resources/Assets')
    info=dict(CFBundleName='GridLassoProbe',CFBundleIdentifier='com.lzy.PhysicsInk.GridLassoProbe',
              CFBundleExecutable=exe.name,CFBundlePackageType='APPL',CFBundleVersion='edit',LSBackgroundOnly=True)
    (contents/'Info.plist').write_bytes(plistlib.dumps(info))
    support='try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)'
    root='URL(fileURLWithPath:"'+folder+'",isDirectory:true)'
    files=[]
    for source in sorted((src/'Core').glob('*.swift'))+[src/'App'/f for f in ('Paper.swift','PenFixture.swift','LockedInk.swift','BoardSession.swift','NotebookArchive.swift')]:
        target=tmp/source.name
        text=source.read_text()
        if source.name=='InkRenderer.swift' and support not in text:raise RuntimeError('Isolation unavailable')
        text=text.replace(support,root).replace('URL.documentsDirectory',root).replace('UserDefaults.standard','EditPreferences.shared')
        if any(x in text for x in ('.applicationSupportDirectory','.documentDirectory','.documentsDirectory','UserDefaults.standard')):
            raise RuntimeError('Unexpected storage access in '+source.name)
        if source.name=='Paper.swift':text+='\n'+Path('tests/mixed-grid-lasso.swift').read_text()
        if source.name=='BoardSession.swift':
            text+='\nextension BoardSession { func testWait() async {await job?.value} }\n'
            text=text.replace('try await Task.sleep(nanoseconds:UInt64(delay*1_000_000_000))','_ = delay')
        target.write_text(text)
        files.append(target)
    subprocess.run(['xcrun','--sdk','macosx','swiftc','-j','2','-swift-version','5','-parse-as-library',
        '-module-name','GridLassoProbe','-target','arm64-apple-ios18.0-macabi','-sdk',sdk,
        '-I',lib/'usr/include','-F',lib/'System/Library/Frameworks','-L',lib/'usr/lib','-o',exe,*files],check=True)
    env=dict(os.environ,TMPDIR=folder+'/',HOME=folder,CFFIXED_USER_HOME=folder,EDIT_PROBE_ROOT=folder)
    raise SystemExit(subprocess.run([exe],env=env,timeout=180).returncode)
PY

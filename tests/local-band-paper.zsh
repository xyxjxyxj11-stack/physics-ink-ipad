#!/bin/zsh
# Offline Catalyst regression. The paper, preferences and documents live only
# inside the temporary host. Tests can inspect private layers in the test copy.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - <<'PY'
import os, plistlib, subprocess, tempfile
from pathlib import Path
sdk=Path(os.environ['SDK_PATH'])
lib=sdk/'System/iOSSupport'
src=Path('物理板书.swiftpm')
with tempfile.TemporaryDirectory(prefix='Ink-Band-') as folder:
    tmp=Path(folder)
    contents=tmp/'LocalBandProbe.app/Contents'
    exe=contents/'MacOS/LocalBandProbe'
    exe.parent.mkdir(parents=True)
    info=dict(CFBundleName='LocalBandProbe',CFBundleIdentifier='com.lzy.PhysicsInk.LocalBandProbe',
              CFBundleExecutable=exe.name,CFBundlePackageType='APPL',CFBundleVersion='edit',LSBackgroundOnly=True)
    (contents/'Info.plist').write_bytes(plistlib.dumps(info))
    support='try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)'
    root='URL(fileURLWithPath:"'+folder+'",isDirectory:true)'
    files=[]
    for source in sorted((src/'Core').glob('*.swift'))+[src/'App'/f for f in ('Paper.swift','PenFixture.swift','LockedInk.swift','NotebookArchive.swift')]:
        target=tmp/source.name
        text=source.read_text()
        if source.name=='InkRenderer.swift' and support not in text:raise RuntimeError('Isolation unavailable')
        text=text.replace(support,root).replace('URL.documentsDirectory',root).replace('UserDefaults.standard','LocalDefaults.shared')
        if any(x in text for x in ('.applicationSupportDirectory','.documentDirectory','.documentsDirectory','UserDefaults.standard')):
            raise RuntimeError('Unexpected storage access in '+source.name)
        if source.name=='Paper.swift':text+='\n'+Path('tests/local-band-paper.swift').read_text()
        target.write_text(text)
        files.append(target)
    subprocess.run(['xcrun','--sdk','macosx','swiftc','-swift-version','5','-parse-as-library',
        '-module-name','LocalBandProbe','-target','arm64-apple-ios18.0-macabi','-sdk',sdk,
        '-I',lib/'usr/include','-F',lib/'System/Library/Frameworks','-L',lib/'usr/lib','-o',exe,*files],check=True)
    env=dict(os.environ,TMPDIR=folder+'/',HOME=folder,CFFIXED_USER_HOME=folder,LOCAL_BAND_HOME=folder)
    subprocess.run([exe],env=env,timeout=100,check=True)
PY

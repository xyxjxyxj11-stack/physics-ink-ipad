#!/bin/zsh
# Offline Catalyst regression. The board, preferences and documents live only
# inside the temporary host. Tests can inspect private layers in the test copy.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - <<'PY'
import os, plistlib, shutil, subprocess, tempfile
from pathlib import Path
sdk=Path(os.environ['SDK_PATH'])
lib=sdk/'System/iOSSupport'
src=Path('物理板书.swiftpm')
with tempfile.TemporaryDirectory(prefix='Ink-Bilingual-') as folder:
    tmp=Path(folder)
    contents=tmp/'AutoBilingual.app/Contents'
    exe=contents/'MacOS/AutoBilingual'
    exe.parent.mkdir(parents=True)
    shutil.copytree(src/'Assets',contents/'Resources/Assets')
    info=dict(CFBundleName='AutoBilingual',CFBundleIdentifier='com.lzy.PhysicsInk.AutoBilingual',
              CFBundleExecutable=exe.name,CFBundlePackageType='APPL',CFBundleVersion='edit',LSBackgroundOnly=True)
    (contents/'Info.plist').write_bytes(plistlib.dumps(info))
    support='try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)'
    root='URL(fileURLWithPath:ProcessInfo.processInfo.environment["EDIT_PROBE_ROOT"]!,isDirectory:true)'
    files=[]
    for source in sorted((src/'Core').glob('*.swift'))+[src/'App'/f for f in ('Paper.swift','PenFixture.swift','LockedInk.swift','BoardSession.swift','NotebookArchive.swift')]:
        target=tmp/source.name
        text=source.read_text()
        if source.name=='InkRenderer.swift' and support not in text:raise RuntimeError('Isolation unavailable')
        text=text.replace(support,root).replace('URL.documentsDirectory',root).replace('UserDefaults.standard','EditPreferences.shared')
        if any(x in text for x in ('.applicationSupportDirectory','.documentDirectory','.documentsDirectory','UserDefaults.standard')):
            raise RuntimeError('Unexpected storage access in '+source.name)
        if source.name=='Paper.swift':text+='\n'+Path('tests/auto-bilingual.swift').read_text()
        if source.name=='BoardSession.swift':
            text+='\nextension BoardSession { func testWait() async {await job?.value} }\n'
        target.write_text(text)
        files.append(target)
    subprocess.run(['xcrun','--sdk','macosx','swiftc','-whole-module-optimization','-swift-version','5','-parse-as-library',
        '-module-name','AutoBilingual','-target','arm64-apple-ios18.0-macabi','-sdk',sdk,
        '-I',lib/'usr/include','-F',lib/'System/Library/Frameworks','-L',lib/'usr/lib','-o',exe,*files],check=True)
    home=str(tmp/'home')
    Path(home).mkdir()
    env=dict(os.environ,TMPDIR=home+'/',HOME=home,CFFIXED_USER_HOME=home,EDIT_PROBE_ROOT=home)
    subprocess.run([exe],env=env,check=True,timeout=240)
PY

#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - "$@" <<'PY'
import os, plistlib, shutil, subprocess, sys, tempfile
from pathlib import Path
sdk=Path(os.environ['SDK_PATH'])
lib=sdk/'System/iOSSupport'
src=Path('物理板书.swiftpm')
with tempfile.TemporaryDirectory(prefix='InkBoard-probe-') as folder:
    tmp=Path(folder)
    contents=tmp/'SessionTest.app/Contents'
    exe=contents/'MacOS/SessionTest'
    exe.parent.mkdir(parents=True)
    resources=contents/'Resources'
    shutil.copytree(src/'Assets', resources/'Assets')
    info=dict(CFBundleName='PhysicsBoardTest',CFBundleIdentifier='com.lzy.PhysicsInk.SessionTest',
        CFBundleExecutable=exe.name,CFBundlePackageType='APPL',CFBundleVersion='test-session',LSBackgroundOnly=True)
    (contents/'Info.plist').write_bytes(plistlib.dumps(info))
    # Redirect only the test's application-support and documents directories.
    core=[]
    support='--support' in sys.argv[1:]
    files=['Paper.swift','PenFixture.swift','LockedInk.swift','BoardSession.swift']
    if support:files.append('SupportPanel.swift')
    for s in sorted((src/'Core').glob('*.swift'))+[src/'App'/p for p in files]:
        target=tmp/s.name
        text=s.read_text().replace('try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)','URL(fileURLWithPath:"'+folder+'",isDirectory:true)').replace('URL.documentsDirectory','URL(fileURLWithPath:"'+folder+'",isDirectory:true)')
        target.write_text(text)
        core.append(target)
    subprocess.run(['xcrun','--sdk','macosx','swiftc','-swift-version','5','-parse-as-library',
        '-module-name','BoardProbe','-target','arm64-apple-ios18.0-macabi','-sdk',sdk,
        '-I',lib/'usr/include','-F',lib/'System/Library/Frameworks','-L',lib/'usr/lib',
        '-o',exe,*core,('tests/support.swift' if support else 'tests/board-session.swift')],check=True)
    env=dict(os.environ,TMPDIR=folder+'/')
    args=[folder,'--ink-check'] if support else sys.argv[1:]
    sys.exit(subprocess.run([exe,*args],env=env,timeout=90).returncode)
PY

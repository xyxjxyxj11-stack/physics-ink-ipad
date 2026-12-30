"""Exercise a real B6, B9, B10, B11, B12, B13 or B14 upgrade and editable archive recovery.
Run with --baseline ipad-b6, ipad-b9, ipad-b10, ipad-b11, ipad-b12, ipad-b13 or ipad-b14 from a tagged Apple silicon clone.
Only synthetic data is created in a temporary, verified app-support path.
"""
from pathlib import Path
import argparse
import os
import plistlib
import shutil
import subprocess as sp
import tempfile

project = Path(__file__).resolve().parents[1]
os.chdir(project)
pinned={'ipad-b6':'339de93b5c50e1e78a38ac05479ce6d2f1755ed2',
        'ipad-b9':'3111fc93635a6df9a01a84fb283d5cfa241bdad0',
        'ipad-b10':'17eaecfa3538096c4ea3ff35c69133c08029fda5',
        'ipad-b11':'bb91c315b8c4b1b3f5d2f83b8c187d32363f72a7',
        'ipad-b12':'3141535174ed8a65fc52296fc301e6e1ac425dad',
        'ipad-b13':'1ccf9b277846549bad0748bd650f2a139505c763',
        'ipad-b14':'f62c0992d0b407ee878458e36587bed44c64cfd8'}
parser=argparse.ArgumentParser()
parser.add_argument('--baseline',choices=pinned.keys(),default='ipad-b6')
tag=parser.parse_args().baseline
previous=pinned[tag]
assert sp.check_output(['git','rev-parse',tag+'^{commit}'],text=True).strip()==previous
print("Upgrade from",tag,flush=True)
sdk = Path(sp.check_output(['xcrun','--sdk','macosx','--show-sdk-path'],text=True).strip())
lib = sdk/'System/iOSSupport'
package = '物理板书.swiftpm'

def compile_app(source: Path, folder: Path, home: Path, old: bool) -> Path:
    app=folder/'Upgrade.app'/'Contents'
    exe=app/'MacOS'/'Upgrade'
    exe.parent.mkdir(parents=True)
    shutil.copytree(source/package/'Assets',app/'Resources'/'Assets')
    info=dict(CFBundleName='PhysicsInkUpgrade',CFBundleIdentifier='com.testonly.ink.upgrade',
        CFBundleExecutable=exe.name,CFBundlePackageType='APPL',CFBundleVersion='upgrade',LSBackgroundOnly=True)
    (app/'Info.plist').write_bytes(plistlib.dumps(info))
    support='try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)'
    root='URL(fileURLWithPath:"'+str(home)+'",isDirectory:true)'
    files=[]
    inputs=sorted((source/package/'Core').glob('*.swift'))+[source/package/'App'/item for item in (
        'BoardSession.swift','PenFixture.swift','LockedInk.swift','Paper.swift','NotebookArchive.swift')]
    for item in inputs:
        body=item.read_text()
        if item.name=='InkRenderer.swift' and body.count(support)!=1: raise RuntimeError('Unknown support location')
        body=body.replace(support,root).replace('URL.documentsDirectory',root)
        body=body.replace('UserDefaults.standard','UpgradePreferences.shared')
        if any(key in body for key in ('.applicationSupportDirectory','.documentDirectory','.documentsDirectory','UserDefaults.standard')):
            raise RuntimeError('Cannot isolate path in '+item.name)
        target=folder/item.name
        target.write_text(body)
        files.append(target)
    # Use the same immutable, isolated fixture inputs for the two processes.
    for script in ['formula-pencil.swift','upgrade.swift']:
        shutil.copyfile(project/'tests'/script,folder/script)
    shutil.copyfile(source/'tests/science-fixture.swift',folder/'science-fixture.swift')
    sp.run(['xcrun','--sdk','macosx','swiftc','-swift-version','5','-parse-as-library',
            '-module-name','UpgradeTest','-target','arm64-apple-ios18.0-macabi','-sdk',sdk,
            '-I',lib/'usr/include','-F',lib/'System/Library/Frameworks','-L',lib/'usr/lib',
            *(['-DFRACTION_UPGRADE',folder/'formula-pencil.swift'] if tag in ('ipad-b10','ipad-b11','ipad-b12','ipad-b13','ipad-b14') else []),
            *(['-DEQUATION_UPGRADE'] if tag in ('ipad-b11','ipad-b12','ipad-b13','ipad-b14') else []),
            *(['-DBASELINE'] if old else []),'-o',exe,*files,folder/'science-fixture.swift',
            folder/'upgrade.swift'],check=True)
    return exe

with tempfile.TemporaryDirectory(prefix='InkUpgrade-') as scratch:
    root=Path(scratch)
    home=root/'shared-test-library'
    home.mkdir()
    archive=root/'previous.tar'
    snapshot=root/'previous'
    snapshot.mkdir()
    sp.run(['git','archive','--format=tar','-o',archive,previous,'--',package,'tests/science-fixture.swift'],check=True)
    sp.run(['/usr/bin/tar','-xf',archive,'-C',snapshot],check=True)
    env=dict(os.environ,HOME=str(home),CFFIXED_USER_HOME=str(home),TMPDIR=scratch+'/',UPGRADE_TEST=str(home))
    old_app=compile_app(snapshot,root/tag,home,True)
    sp.run([old_app],check=True,timeout=100,env=env)
    new_app=compile_app(project,root/'latest',home,False)
    for mode in ['--upgrade','--cold-reopen']:
        print(mode,flush=True)
        sp.run([new_app,mode],check=True,timeout=130,env=env)

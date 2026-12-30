"""Exercise a real B6, B9, B10 or B11 upgrade and editable archive recovery.
Run with --baseline ipad-b6, ipad-b9, ipad-b10 or ipad-b11 from a tagged Apple silicon clone.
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
        'ipad-b11':'bb91c315b8c4b1b3f5d2f83b8c187d32363f72a7'}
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
    sp.run(['xcrun','--sdk','macosx','swiftc','-swift-version','5','-parse-as-library',
            '-module-name','UpgradeTest','-target','arm64-apple-ios18.0-macabi','-sdk',sdk,
            '-I',lib/'usr/include','-F',lib/'System/Library/Frameworks','-L',lib/'usr/lib',
            *(['-DFRACTION_UPGRADE',project/'tests/formula-pencil.swift'] if tag in ('ipad-b10','ipad-b11') else []),
            *(['-DEQUATION_UPGRADE'] if tag=='ipad-b11' else []),
            *(['-DBASELINE'] if old else []),'-o',exe,*files,source/'tests/science-fixture.swift',
            project/'tests/upgrade.swift'],check=True)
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

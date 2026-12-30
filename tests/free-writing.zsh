#!/bin/zsh
# Offline Catalyst regression. The board, preferences and documents live only
# inside the temporary host. Tests can inspect private layers in the test copy.
# --proof [directory] exports the uncorrected native and typeset views of one page.
set -euo pipefail
out=""
if (( $# )); then
    [[ "$1" == --proof && $# -le 2 ]] || { print -u2 "Usage: $0 [--proof [directory]]"; exit 2; }
    dest="${2:-tmp/free-writing-proof}"
    out="${dest:A}"
fi
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - "$out" <<'PY'
import sys, os, plistlib, shutil, subprocess, tempfile
from pathlib import Path
sdk=Path(os.environ['SDK_PATH'])
lib=sdk/'System/iOSSupport'
src=Path('物理板书.swiftpm')
with tempfile.TemporaryDirectory(prefix='Ink-Free-') as folder:
    tmp=Path(folder)
    contents=tmp/'FreeWritingProbe.app/Contents'
    exe=contents/'MacOS/FreeWritingProbe'
    exe.parent.mkdir(parents=True)
    shutil.copytree(src/'Assets',contents/'Resources/Assets')
    info=dict(CFBundleName='FreeWritingProbe',CFBundleIdentifier='com.lzy.PhysicsInk.FreeWritingProbe',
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
        if source.name=='Paper.swift':text+='\n'+Path('tests/free-writing.swift').read_text()
        if source.name=='BoardSession.swift':
            text+='\nextension BoardSession { func testWait() async {await job?.value} }\n'
        target.write_text(text)
        files.append(target)
    subprocess.run(['xcrun','--sdk','macosx','swiftc','-j','2','-whole-module-optimization','-swift-version','5','-parse-as-library',
        '-module-name','FreeWritingProbe','-target','arm64-apple-ios18.0-macabi','-sdk',sdk,
        '-I',lib/'usr/include','-F',lib/'System/Library/Frameworks','-L',lib/'usr/lib','-o',exe,*files],check=True)
    cases=[('V','HEAT',45),('V','土木工',49),('H','HEAT',39),('H','土木工',50),('H','F=ma',40)]
    proof=sys.argv[1]
    if proof: cases=[('H','HEAT',39)]
    failed=[]
    for i,(axis,word,pitch) in enumerate(cases):
        home=str(tmp/f'home{i}')
        Path(home).mkdir()
        env=dict(os.environ,TMPDIR=home+'/',HOME=home,CFFIXED_USER_HOME=home,EDIT_PROBE_ROOT=home)
        if proof:env['FREE_INK_PROOF']=home
        result=subprocess.run([exe,axis,word,str(pitch)],env=env,timeout=240)
        if result.returncode: failed.append((axis,word,pitch))
    if failed: raise SystemExit(f'Free writing cases failed {failed}')
    if proof:
        out=Path(proof)
        out.mkdir(exist_ok=True,parents=True)
        for name in ('original.pdf','typeset.pdf'):shutil.copyfile(Path(home)/name,out/name)
        print("Exported",out)
PY

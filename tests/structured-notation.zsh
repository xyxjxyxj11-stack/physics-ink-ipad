#!/bin/zsh
# Exercise only synthetic local templates in a disposable Catalyst bundle.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - "$@" <<'PY'
import os, plistlib, shutil, subprocess, sys, tempfile
from pathlib import Path
sdk=Path(os.environ["SDK_PATH"])
lib=sdk/"System/iOSSupport"
src=Path("物理板书.swiftpm")
with tempfile.TemporaryDirectory(prefix="Physics-Notation-") as folder:
    tmp=Path(folder)
    contents=tmp/"Notation.app/Contents"
    exe=contents/"MacOS/Notation"
    exe.parent.mkdir(parents=True)
    shutil.copytree(src/"Assets",contents/"Resources/Assets")
    info=dict(CFBundleName="Notation",CFBundleIdentifier="com.lzy.PhysicsInk.NotationProbe",
              CFBundleExecutable=exe.name,CFBundlePackageType="APPL",CFBundleVersion="1",LSBackgroundOnly=True)
    (contents/"Info.plist").write_bytes(plistlib.dumps(info))
    support="try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)"
    root='URL(fileURLWithPath:"'+folder+'",isDirectory:true)'
    files=[]
    for source in sorted((src/"Core").glob("*.swift")):
        target=tmp/source.name
        text=source.read_text()
        if source.name=="InkRenderer.swift" and support not in text:raise RuntimeError("Cannot isolate storage")
        text=text.replace(support,root).replace("URL.documentsDirectory",root)
        if any(x in text for x in (".applicationSupportDirectory",".documentDirectory",".documentsDirectory","UserDefaults.standard")):
            raise RuntimeError("Unexpected storage access in "+source.name)
        target.write_text(text)
        files.append(target)
    subprocess.run(["xcrun","--sdk","macosx","swiftc","-swift-version","5","-parse-as-library",
        "-module-name","NotationProbe","-target","arm64-apple-ios18.0-macabi","-sdk",sdk,
        "-I",lib/"usr/include","-F",lib/"System/Library/Frameworks","-L",lib/"usr/lib","-o",exe,
        *files,src/"App/PenFixture.swift","tests/greek-fixture.swift","tests/formula-pencil.swift","tests/fraction-parity.swift","tests/structured-notation.swift"],check=True)
    env=dict(os.environ,TMPDIR=folder+"/",HOME=folder,CFFIXED_USER_HOME=folder,NOTATION_HOME=folder)
    shutil.copyfile(Path("tests/fixtures/03-bilingual.png"),tmp/"line.png")
    subprocess.run([exe],env=env,timeout=90,check=True)
    if "--proof" in sys.argv:
        out=Path("tmp/notation-proof")
        pdf=out/"notation.pdf"
        if any(p.is_symlink() for p in (out.parent,out,pdf)):raise RuntimeError("Unexpected symlink")
        out.mkdir(exist_ok=True,parents=True)
        shutil.copyfile(tmp/"notation.pdf",pdf)
        print("PDF",pdf)
        for name in ("fractions.pdf","handwritten-fractions.pdf","fraction-parity.pdf","handwritten-equations.pdf","equation-parity.pdf","mixed-default.pdf","mixed-english.pdf","mixed-both.pdf","bilingual-parity.pdf"):
            tall=out/name
            if tall.is_symlink():raise RuntimeError("Unexpected symlink")
            shutil.copyfile(tmp/name,tall)
            print("PDF",tall)
PY

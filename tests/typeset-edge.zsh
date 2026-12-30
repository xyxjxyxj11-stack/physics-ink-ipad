#!/bin/zsh
# Local Catalyst test. The app's copy of the support directory, font shelf,
# and all fixtures live together in a disposable folder inside this checkout.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - <<'PY'
import os, plistlib, shutil, subprocess, sys, tempfile
from pathlib import Path

src = Path("物理板书.swiftpm")
sdk = Path(os.environ["SDK_PATH"])
support = sdk / "System/iOSSupport"
root = Path("tmp")
if root.is_symlink(): raise RuntimeError("Unexpected temp symlink")
root.mkdir(exist_ok=True)
with tempfile.TemporaryDirectory(dir=root, prefix="typeset-") as folder:
    tmp = Path(folder).resolve()
    contents=tmp/"TypeProbe.app/Contents"
    exe=contents/"MacOS/TypeProbe"
    exe.parent.mkdir(parents=True)
    shutil.copytree(src/"Assets/Web",contents/"Resources/Assets/Web")
    (contents/"Info.plist").write_bytes(plistlib.dumps(dict(
        CFBundleName="TypeProbe",CFBundleIdentifier="io.test.temporary.InkTypeProbe",
        CFBundleExecutable=exe.name,CFBundlePackageType="APPL",CFBundleVersion="1",LSBackgroundOnly=True)))
    subprocess.run([sys.executable,"tests/typeset-edge-otf.py",tmp/"InkGeometry-Regular.otf"],check=True)
    file=src/"Core/InkRenderer.swift"
    source=file.read_text()
    supportPath="try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)"
    if source.count(supportPath)!=1: raise RuntimeError("Cannot isolate support folder")
    source=source.replace(supportPath,'URL(fileURLWithPath:ProcessInfo.processInfo.environment["TYPESET_DIR"]!,isDirectory:true)')
    renderer=tmp/file.name
    renderer.write_text(source)
    core=sorted(f for f in (src/"Core").glob("*.swift") if f!=file)
    subprocess.run(["xcrun","--sdk","macosx","swiftc","-swift-version","5","-parse-as-library",
                    "-whole-module-optimization","-module-name","TypeProbe",
                    "-target","arm64-apple-ios18.0-macabi","-sdk",sdk,
                    "-I",support/"usr/include","-F",support/"System/Library/Frameworks","-L",support/"usr/lib",
                    "-o",exe,*core,renderer,"tests/typeset-edge.swift"],check=True)
    env=dict(os.environ,TYPESET_DIR=str(tmp),TMPDIR=str(tmp)+"/",HOME=str(tmp),CFFIXED_USER_HOME=str(tmp))
    subprocess.run([exe],env=env,check=True,timeout=100)
PY

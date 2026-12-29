#!/bin/zsh
# All strokes are synthetic. The Catalyst app receives an isolated temporary
# home and settings, never the user's notebook folder or preferences.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - "$@" <<'PY'
from pathlib import Path
import os, plistlib, shutil, subprocess, sys, tempfile
src=Path("物理板书.swiftpm")
sdk=Path(os.environ["SDK_PATH"])
support=sdk/"System/iOSSupport"
with tempfile.TemporaryDirectory(prefix="IndexProbe-") as folder:
    root=Path(folder)
    contents=root/"IndexProbe.app/Contents"
    exe=contents/"MacOS/IndexProbe"
    exe.parent.mkdir(parents=True)
    shutil.copytree(src/"Assets",contents/"Resources/Assets")
    (contents/"Info.plist").write_bytes(plistlib.dumps(dict(CFBundleName="IndexProbe",CFBundleIdentifier="com.lzy.PhysicsInk.IndexProbe",CFBundleExecutable=exe.name,CFBundlePackageType="APPL",CFBundleVersion="index-test",LSBackgroundOnly=True)))
    files=[]
    for p in sorted((src/"Core").glob("*.swift"))+[src/"App"/f for f in ("PenFixture.swift","Paper.swift","LockedInk.swift","BoardSession.swift","NotebookArchive.swift")]:
        s=p.read_text()
        target=root/p.name
        old="try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)"
        local='URL(fileURLWithPath:ProcessInfo.processInfo.environment["INDEX_HOME"]!,isDirectory:true)'
        if p.name=="InkRenderer.swift" and old not in s:raise RuntimeError("Storage location changed")
        s=s.replace(old,local).replace("URL.documentsDirectory",local).replace("UserDefaults.standard","ProbePreferences.shared")
        if any(v in s for v in [".applicationSupportDirectory",".documentDirectory",".documentsDirectory","UserDefaults.standard"]):
            raise RuntimeError("Unexpected storage access in "+p.name)
        target.write_text(s)
        files.append(target)
    subprocess.run(["xcrun","--sdk","macosx","swiftc","-swift-version","5","-parse-as-library","-O","-whole-module-optimization",
                    "-module-name","IndexProbe","-target","arm64-apple-ios18.0-macabi","-sdk",sdk,
                    "-I",support/"usr/include","-F",support/"System/Library/Frameworks","-L",support/"usr/lib",
                    "-o",exe,*files,"tests/greek-fixture.swift","tests/formula-pencil.swift","tests/moving-index.swift"],check=True)
    env=dict(os.environ,TMPDIR=folder+"/",HOME=folder,CFFIXED_USER_HOME=folder,INDEX_HOME=folder)
    subprocess.run([exe,*sys.argv[1:]],env=env,timeout=150,check=True)
PY

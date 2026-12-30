#!/bin/zsh
# A disposable Catalyst bundle. The probe uses only generated pages and PDFs.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - <<'PY'
import os, plistlib, subprocess, tempfile
from pathlib import Path

sdk = Path(os.environ["SDK_PATH"])
lib = sdk / "System/iOSSupport"
src = Path("物理板书.swiftpm")
with tempfile.TemporaryDirectory(prefix="GridArchive-") as folder:
    app = Path(folder) / "Probe.app/Contents"
    exe = app / "MacOS/Probe"
    exe.parent.mkdir(parents=True)
    assets = app / "Resources/Assets"
    assets.mkdir(parents=True)
    for name in ("FormulaExtras.json", "FormulaPlates.json"):
        (assets / name).write_bytes((src / "Assets" / name).read_bytes())
    info = dict(CFBundleName="GridArchive", CFBundleIdentifier="io.test.temporary.GridArchive",
                CFBundleExecutable=exe.name, CFBundlePackageType="APPL", CFBundleVersion="1", LSBackgroundOnly=True)
    (app / "Info.plist").write_bytes(plistlib.dumps(info))
    subprocess.run(["xcrun", "--sdk", "macosx", "swiftc", "-swift-version", "5", "-parse-as-library",
        "-target", "arm64-apple-ios18.0-macabi", "-sdk", sdk, "-I", lib / "usr/include",
        "-F", lib / "System/Library/Frameworks", "-L", lib / "usr/lib", "-o", exe,
        *sorted((src / "Core").glob("*.swift")),
        *(src / "App" / name for name in ("Paper.swift", "LockedInk.swift", "PenFixture.swift", "NotebookArchive.swift")),
        "tests/grid-archive.swift"], check=True)
    env = dict(os.environ, HOME=folder, CFFIXED_USER_HOME=folder, TMPDIR=folder + "/")
    subprocess.run([exe, folder], env=env, check=True, timeout=90)
PY

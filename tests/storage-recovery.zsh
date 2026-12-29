#!/bin/zsh
# Run an isolated, transient Catalyst process. No real volume is filled and
# no file outside the probe's notebook directories is modified for faults.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - "$@" <<'PY'
import os, plistlib, subprocess, sys, tempfile
from pathlib import Path
sdk = Path(os.environ["SDK_PATH"])
support = sdk / "System/iOSSupport"
src = Path("物理板书.swiftpm")
with tempfile.TemporaryDirectory(prefix="PaperStorage-") as folder:
    root = Path(folder)
    contents = root / "Probe.app/Contents"
    exe = contents / "MacOS/Probe"
    exe.parent.mkdir(parents=True)
    info = dict(CFBundleName="PaperStorageProbe", CFBundleIdentifier="io.test.temporary.PaperStorageProbe",
                CFBundleExecutable=exe.name, CFBundlePackageType="APPL", CFBundleVersion="1", LSBackgroundOnly=True)
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    test = root / "TemporaryPaper.swift"
    test.write_text((src / "App/Paper.swift").read_text() + "\n" + Path("tests/storage-recovery.swift").read_text())
    subprocess.run([
        "xcrun", "--sdk", "macosx", "swiftc", "-swift-version", "5", "-parse-as-library",
        "-D", "STORAGE_PROBE", "-module-name", "PaperStorageProbe", "-target", "arm64-apple-ios18.0-macabi",
        "-sdk", sdk, "-I", support / "usr/include", "-F", support / "System/Library/Frameworks",
        "-L", support / "usr/lib", "-o", exe, *sorted((src/"Core").glob("*.swift")), test
    ], check=True)
    env = dict(os.environ, TMPDIR=folder + "/", HOME=folder, CFFIXED_USER_HOME=folder)
    sys.exit(subprocess.run([exe, folder], env=env, timeout=100).returncode)
PY

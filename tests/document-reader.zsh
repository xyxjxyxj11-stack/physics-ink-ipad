#!/bin/zsh
# Builds a throwaway Catalyst process. All inputs and output live in a fresh
# temporary directory. No installation, signature or notebook access.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - "$@" <<'PY'
import os, plistlib, subprocess, sys, tempfile
from pathlib import Path

sdk = Path(os.environ["SDK_PATH"])
support = sdk / "System/iOSSupport"
with tempfile.TemporaryDirectory(prefix="PhysicsInk-document-") as folder:
    contents = Path(folder) / "ReaderProbe.app/Contents"
    exe = contents / "MacOS/ReaderProbe"
    exe.parent.mkdir(parents=True)
    info = dict(CFBundleName="ReaderProbe", CFBundleIdentifier="io.test.temporary.PhysicsInkDocumentProbe",
                CFBundleExecutable=exe.name, CFBundlePackageType="APPL",
                CFBundleVersion="1", LSBackgroundOnly=True)
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    subprocess.run([
        "xcrun", "--sdk", "macosx", "swiftc", "-swift-version", "5", "-parse-as-library",
        "-module-name", "DocumentProbe", "-target", "arm64-apple-ios18.0-macabi",
        "-sdk", sdk, "-I", support / "usr/include", "-F", support / "System/Library/Frameworks",
        "-L", support / "usr/lib", "-o", exe, "物理板书.swiftpm/App/DocumentReader.swift",
        "tests/document-reader.swift"
    ], check=True)
    env = dict(os.environ, TMPDIR=folder + "/")
    sys.exit(subprocess.run([exe, folder, *sys.argv[1:]], env=env, timeout=60).returncode)
PY

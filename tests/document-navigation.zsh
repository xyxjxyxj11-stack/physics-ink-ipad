#!/bin/zsh
# Isolate the synthetic PDF, PencilKit traces, catalog and app preferences.
# No iPad, provisioning, preexisting paper catalog or external documents.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - "$@" <<'PY'
import os, plistlib, subprocess, sys, tempfile
from pathlib import Path

if sys.argv[1:] not in ([], ["--paper-only"]):
    sys.exit("usage: zsh tests/document-navigation.zsh [--paper-only]")
sdk = Path(os.environ["SDK_PATH"])
support = sdk / "System/iOSSupport"
src = Path("物理板书.swiftpm")
core = sorted((src / "Core").glob("*.swift"))
with tempfile.TemporaryDirectory(prefix="PhysicsInk-document-") as folder:
    root = Path(folder)
    contents = root / "Navigation.app/Contents"
    exe = contents / "MacOS/Probe"
    exe.parent.mkdir(parents=True)
    info = dict(CFBundleName="DocumentProbe", CFBundleIdentifier="io.test.temporary.InkDocumentProbe",
                CFBundleExecutable=exe.name, CFBundlePackageType="APPL",
                CFBundleVersion="1", LSBackgroundOnly=True)
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    # A same-file extension permits testFolder: and private viewport inspection
    # without exposing a test-only initializer in the production app.
    test = root / "Navigation.swift"
    test.write_text((src / "App/Paper.swift").read_text() + "\n" +
                    Path("tests/document-navigation.swift").read_text())
    subprocess.run([
        "xcrun", "--sdk", "macosx", "swiftc", "-swift-version", "5", "-parse-as-library",
        "-module-name", "NavigationProbe", "-target", "arm64-apple-ios18.0-macabi",
        "-sdk", sdk, "-I", support / "usr/include", "-F", support / "System/Library/Frameworks",
        "-L", support / "usr/lib", "-o", exe, *core, src / "App/DocumentReader.swift", test
    ], check=True)
    env = dict(os.environ, TMPDIR=folder + "/", HOME=folder, CFFIXED_USER_HOME=folder,
               DOCUMENT_PROBE_FOLDER=folder)
    sys.exit(subprocess.run([exe, *sys.argv[1:]], env=env, timeout=90).returncode)
PY

#!/bin/zsh
# Load a synthetic BoardSession and PencilKit notebook. Neither user documents
# nor a previously installed app's support directory are visible to the probe.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - "$@" <<'PY'
import os, plistlib, subprocess, sys, tempfile
from pathlib import Path
sdk = Path(os.environ["SDK_PATH"])
support = sdk / "System/iOSSupport"
src = Path("物理板书.swiftpm")
with tempfile.TemporaryDirectory(prefix="PaperMetadata-") as folder:
    root = Path(folder)
    contents = root / "Probe.app/Contents"
    exe = contents / "MacOS/Probe"
    exe.parent.mkdir(parents=True)
    info = dict(CFBundleName="PaperMetadataProbe", CFBundleIdentifier="io.test.temporary.PaperMetadataProbe",
                CFBundleExecutable=exe.name, CFBundlePackageType="APPL", CFBundleVersion="1", LSBackgroundOnly=True)
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    swift = []
    for file in sorted((src/"Core").glob("*.swift")) + [src/"App"/f for f in
            ["Paper.swift", "PenFixture.swift", "LockedInk.swift", "BoardSession.swift", "NotebookArchive.swift"]]:
        to = root / file.name
        text = file.read_text()
        path = 'URL(fileURLWithPath:"' + folder + '",isDirectory:true)'
        if file.name == "InkRenderer.swift":
            original = 'try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)'
            if text.count(original) != 1:
                raise RuntimeError("Storage redirection no longer matches. Refusing to start probe.")
            text = text.replace(original, path)
        if file.name == "BoardSession.swift":
            text += "\n" + Path("tests/storage-attachments.swift").read_text()
        to.write_text(text.replace("URL.documentsDirectory", path))
        swift.append(to)
    subprocess.run([
        "xcrun", "--sdk", "macosx", "swiftc", "-swift-version", "5", "-parse-as-library",
        "-D", "STORAGE_PROBE", "-module-name", "PaperMetadataProbe", "-target", "arm64-apple-ios18.0-macabi",
        "-sdk", sdk, "-I", support / "usr/include", "-F", support / "System/Library/Frameworks",
        "-L", support / "usr/lib", "-o", exe, *swift
    ], check=True)
    env = dict(os.environ, TMPDIR=folder + "/", HOME=folder, CFFIXED_USER_HOME=folder)
    sys.exit(subprocess.run([exe, folder], env=env, timeout=90).returncode)
PY

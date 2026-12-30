#!/bin/zsh
# Offline settings tests using a fresh temporary directory and preferences suite.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - <<'PY'
import os, subprocess, tempfile
from pathlib import Path
sdk = Path(os.environ["SDK_PATH"])
lib = sdk / "System/iOSSupport"
src = Path("物理板书.swiftpm")
with tempfile.TemporaryDirectory(prefix="InkSettings-") as folder:
    exe = Path(folder) / "SettingsCheck"
    subprocess.run(["xcrun", "--sdk", "macosx", "swiftc", "-swift-version", "5", "-parse-as-library",
        "-target", "arm64-apple-ios18.0-macabi", "-sdk", sdk, "-I", lib/"usr/include",
        "-F", lib/"System/Library/Frameworks", "-L", lib/"usr/lib", "-o", exe,
        *sorted((src/"Core").glob("*.swift")), src/"App/SupportPanel.swift", "tests/backup-edge-settings.swift"],
        check=True)
    env = dict(os.environ, HOME=folder, CFFIXED_USER_HOME=folder, TMPDIR=folder + "/")
    subprocess.run([exe, folder], env=env, check=True, timeout=30)
PY

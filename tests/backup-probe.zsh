#!/bin/zsh
# Local Catalyst probe. Only a transient .app bundle is built, with no iPad,
# provisioning profile, installation, or access to the actual paper catalog.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - "$@" <<'PY'
import os, plistlib, subprocess, sys, tempfile
from pathlib import Path

sdk = Path(os.environ["SDK_PATH"])
support = sdk / "System/iOSSupport"
core = sorted(Path("物理板书.swiftpm/Core").glob("*.swift"))
with tempfile.TemporaryDirectory(prefix="PhysicsInk-check-") as folder:
    contents = Path(folder) / "Probe.app/Contents"
    exe = contents / "MacOS/Probe"
    exe.parent.mkdir(parents=True)
    # PencilKit reads managed preferences using Bundle.main.bundleIdentifier.
    info = dict(CFBundleName="PaperProbe", CFBundleIdentifier="io.test.temporary.PhysicalPaperCheck",
                CFBundleExecutable=exe.name, CFBundlePackageType="APPL",
                CFBundleVersion="1", LSBackgroundOnly=True)
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    test=Path(folder)/"Probe.swift"
    test.write_text(Path("物理板书.swiftpm/App/Paper.swift").read_text() + "\n" +
                    Path("tests/import-batch.swift" if "--batch" in sys.argv else "tests/backup-probe.swift").read_text())
    subprocess.run([
        "xcrun", "--sdk", "macosx", "swiftc", "-swift-version", "5", "-parse-as-library",
        "-module-name", "PaperProbe", "-target", "arm64-apple-ios18.0-macabi",
        "-sdk", sdk, "-I", support / "usr/include", "-F", support / "System/Library/Frameworks",
        "-L", support / "usr/lib", "-o", exe, *core, test, "物理板书.swiftpm/App/PenFixture.swift", "物理板书.swiftpm/App/LockedInk.swift",
        "物理板书.swiftpm/App/NotebookArchive.swift"
    ], check=True)
    env = dict(os.environ, TMPDIR=folder + "/")
    if '--batch' in sys.argv:
        from tools.font_wrap import unpack
        other = Path(folder)/'LongCang-Regular.ttf'
        other.write_bytes(unpack(Path('物理板书.swiftpm/Assets/Web/LongCang-Regular.woff').read_bytes()))
        env['BATCH_FONT'] = str(other)
    cmd=[exe, *sys.argv[1:]]
    if '--scans' in sys.argv and '--batch' in sys.argv:
        import runpy
        scans=Path(folder)/'scans'
        runpy.run_path('tests/scan_fixtures.py')['generate'](scans)
        env['BATCH_SCANS']=str(scans)
        cmd=['/usr/bin/time','-l']+cmd
    sys.exit(subprocess.run(cmd, env=env, timeout=90).returncode)
PY

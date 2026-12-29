#!/bin/zsh
# Synthetic PDF + real PencilKit, local WebKit renderer, archive and PDF stream.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
exec /usr/bin/python3 - "$@" <<'PY'
import os, plistlib, shutil, subprocess, sys, tempfile
from pathlib import Path
sdk = Path(os.environ["SDK_PATH"])
support = sdk / "System/iOSSupport"
src = Path("物理板书.swiftpm")
pair = '--pair' in sys.argv
worksheets = Path('tmp/exam-pair')
with tempfile.TemporaryDirectory(prefix="PDFExport-") as folder:
    root = Path(folder)
    contents = root / "Probe.app/Contents"
    exe = contents / "MacOS/Probe"
    exe.parent.mkdir(parents=True)
    info = dict(CFBundleName="PDFExportProbe", CFBundleIdentifier="io.test.temporary.PDFExportProbe",
                CFBundleExecutable=exe.name, CFBundlePackageType="APPL", CFBundleVersion="1", LSBackgroundOnly=True)
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    shutil.copytree(src / "Assets/Web", contents / "Resources/Assets/Web")
    for name in ("FormulaExtras.json","FormulaPlates.json","FormulaPlates.pdf","Edexcel.json"):
        shutil.copyfile(src/"Assets"/name, contents/"Resources/Assets"/name)
    sources = []
    for source in sorted((src / "Core").glob("*.swift")) + [src / "App" / name for name in
                  ("Paper.swift", "DocumentExport.swift", "LockedInk.swift", "NotebookArchive.swift")]:
        code = source.read_text().replace(
            "try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)",
            'URL(fileURLWithPath:"' + folder + '",isDirectory:true)')
        if ".applicationSupportDirectory" in code:
            raise ValueError("Storage was not isolated")
        if source.name == "Paper.swift":
            code += "\n" + Path("tests/document-export.swift").read_text()
            code += "\n" + Path("tests/exam-pair.swift").read_text()
        temp = root / source.name
        temp.write_text(code)
        sources.append(temp)
    subprocess.run([
        "xcrun", "--sdk", "macosx", "swiftc", "-swift-version", "5", "-parse-as-library",
        "-module-name", "PDFExportProbe", "-target", "arm64-apple-ios18.0-macabi",
        "-sdk", sdk, "-I", support / "usr/include", "-F", support / "System/Library/Frameworks",
        "-L", support / "usr/lib", "-o", exe, *sources
    ], check=True)
    env = dict(os.environ, TMPDIR=folder + "/", HOME=folder, CFFIXED_USER_HOME=folder)
    if pair:
        for name in ('01-杨氏模量.pdf','02-圆周运动.pdf'):
            if worksheets.is_symlink() or (worksheets/name).is_symlink():
                raise RuntimeError('Unexpected exercise path')
            shutil.copyfile(worksheets/name,root/name)
        env['TEST_EXAM_PAIR']='1'
    run=subprocess.run([exe, folder], env=env, timeout=120)
    if pair and run.returncode==0:
        for name in ['exercise-1.pdf','exercise-2.pdf','exercises.physicsink']:
            if (worksheets/name).is_symlink():raise RuntimeError('Unexpected exercise output')
            shutil.copyfile(root/name,worksheets/name)
    if "--proof" in sys.argv and run.returncode==0:
        output=Path("tmp/insert-proof")
        output.mkdir(exist_ok=True)
        for name in ["inserts.pdf","two-pages.pdf"]:
            target=output/name
            if target.is_symlink() or output.is_symlink():raise RuntimeError("Invalid proof path")
            shutil.copyfile(root/name,target)
    sys.exit(run.returncode)
PY

#!/bin/zsh
# Only synthetic glyphs. The harness always injects a temporary storage URL.
set -euo pipefail
cd "$(dirname "$0")/.."
out=tmp/personal-ink
mkdir -p "$out"
core=(物理板书.swiftpm/Core/*.swift)
if [[ ! -e 物理板书.swiftpm/Core/WritingAids.swift && -f "$out/WritingAids.swift" ]]; then
  core+=("$out/WritingAids.swift")
fi
swiftc -O -swift-version 5 "$core[@]" tests/greek-{fixture,pen}.swift tests/personal-ink.swift -o "$out/run"
exec /usr/bin/python3 - "$@" <<'PY'
import subprocess, sys, tempfile
with tempfile.TemporaryDirectory(dir="tmp/personal-ink") as folder:
    sys.exit(subprocess.run(["tmp/personal-ink/run",folder,*sys.argv[1:]],timeout=60).returncode)
PY

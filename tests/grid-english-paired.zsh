#!/bin/zsh
# Compare the old and new paths on identical pixels with one model instance.
# Instrument a disposable copy only. Nothing in the production target is patched.
set -euo pipefail
setopt extendedglob
cd "$(dirname "$0")/.."
d=tmp/grid-english/paired
mkdir -p "$d"
python3 - "$d" <<'PY'
from pathlib import Path
import sys
out=Path(sys.argv[1])
source=Path('物理板书.swiftpm/Core/GridWords.swift').read_text()
before='let punctuation=prose && allowPunctuation ?'
assert source.count(before)==1
source=source.replace(before,'let punctuation=CompareGridWords.enabled && prose && allowPunctuation ?')
source+='\nenum CompareGridWords { static var enabled=false }\n'
(out/'GridWords.swift').write_text(source)
test=Path('tests/grid-english.swift').read_text()
marker='                        let page=try await engine.parseCells('
assert test.count(marker)==1
test=test.replace(marker,'                        for enabled in [false,true] {\n                        CompareGridWords.enabled=enabled\n'+marker)
marker='                        print(line.joined(separator:"\\t"))'
assert test.count(marker)==1
test=test.replace(marker,'                        print((enabled ? "on":"off")+"\\t"+line.joined(separator:"\\t"))\n                        }')
(out/'Compare.swift').write_text(test)
PY
swiftc -j 2 -whole-module-optimization -swift-version 5 物理板书.swiftpm/Core/(*~GridWords).swift \
    "$d/GridWords.swift" tests/greek-fixture.swift "$d/Compare.swift" -o "$d/probe"
for suite in pen fonts; do
    args=()
    if [[ "$suite" == pen ]]; then args=(--pen); fi
    "$d/probe" "${args[@]}" > "$d/$suite.tsv"
    for run in off on; do
        awk -v run="$run" -F '\t' 'NR==1 {print; next} $1==run {sub(/^[^\t]+\t/, ""); print}' "$d/$suite.tsv" > "$d/$suite-$run.tsv"
    done
    python3 tests/grid-english-report.py "$d/$suite-off.tsv" > "$d/$suite-off.txt"
    python3 tests/grid-english-report.py "$d/$suite-on.tsv" "$d/$suite-off.tsv" | tee "$d/$suite-on.txt"
done

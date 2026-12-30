#!/bin/zsh
# An identical raster, word cache and formula cache for both paths.
set -euo pipefail
setopt extendedglob
cd "$(dirname "$0")/.."
d=tmp/grid-latin/regression
mkdir -p "$d"
core=${GRID_LATIN_TEST_CORE:-物理板书.swiftpm/Core}
python3 - "$core/GridReader.swift" "$d/GridReader.swift" <<'PY'
from pathlib import Path
import sys
source,temporary=map(Path,sys.argv[1:])
s=source.read_text()
gate='if relation,let answer'
case='if !GridLatin.allowsLowering(row[j],tall:tall) {continue}'
if s.count(gate)!=1 or s.count(case)!=1:
    raise SystemExit("Cannot isolate the GridLatin rules in this revision")
s=s.replace(gate,'if CompareLatin.on,relation,let answer')
s=s.replace(case,'''if CompareLatin.on {
                            if !GridLatin.allowsLowering(row[j],tall:tall) {continue}
                        } else {
                            if tall {continue}
                            if ["U","S","V"].contains(original),let im=try? Gray.decode(row[j].source),
                               let b=im.inkBox(below:185),GreekSymbols.supportsCapital(im,b,original) {continue}
                        }''')
s+='\nenum CompareLatin {static var on=false}\n'
temporary.write_text(s)
PY
swiftc -j 2 -whole-module-optimization -swift-version 5 "$core"/(*~GridReader).swift \
  "$d/GridReader.swift" tests/greek-fixture.swift tests/grid-latin.swift -o "$d/probe"
"$d/probe" --guards
if [[ "${1:-}" == --guards ]]; then exit 0; fi
"$d/probe" "$@" > "$d/results.tsv"
python3 tests/grid-latin-report.py "$d/results.tsv"

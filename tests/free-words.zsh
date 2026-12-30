#!/bin/zsh
# Synthetic pages, CoreML inference through the free PageEngine.parse entry.
# From any directory: zsh /path/to/free-words.zsh [/project/root]
set -euo pipefail
kit="${0:A:h}"
project="${1:-$kit/..}"
cd "$project"
mkdir -p "${OUTPUT_ROOT:-tmp}"
out="$(mktemp -d "${OUTPUT_ROOT:-tmp}/free-words.XXXXXXXX")"
out="${out:A}"
print "Results $out"
mkdir -p "$out/home"
export HOME="$out/home" CFFIXED_USER_HOME="$out/home" TMPDIR="$out/home/"
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$out/home/clang}"
unset FILTER
nice -n 10 swiftc -O -j 2 -whole-module-optimization -swift-version 5 物理板书.swiftpm/Core/*.swift tests/greek-fixture.swift "$kit/free-words.swift" -o "$out/probe"
nice -n 10 "$out/probe" > "$out/main.tsv"
nice -n 10 "$out/probe" --holdout > "$out/holdout.tsv"
nice -n 10 "$out/probe" --challenge > "$out/challenge.tsv"
python3 - "$out" <<'PY'
import csv, sys
from pathlib import Path
failed=[]
for name,expected,minimum in [('main',232,229),('holdout',116,114),('challenge',268,252)]:
    with (Path(sys.argv[1])/(name+'.tsv')).open() as stream:
        rows=list(csv.DictReader(stream,delimiter='\t'))
    exact=sum(int(r['exact']) for r in rows)
    print(f'{name} {exact}/{len(rows)} complete')
    if len(rows)!=expected or exact<minimum: failed.append(name)
    for a,b in sorted({(r['axis'],r['lang']) for r in rows}):
        group=[r for r in rows if r['axis']==a and r['lang']==b]
        print(f"  {a}-{b} {sum(int(r['exact']) for r in group)}/{len(group)}")
    for r in rows:
        if r['exact']!='1': print(f"  {r['name']} got {r['seen']!r}")
if failed: raise SystemExit('Check missed pages in '+', '.join(failed))
PY

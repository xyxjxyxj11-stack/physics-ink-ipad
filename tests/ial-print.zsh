#!/bin/zsh
# Uses an existing installation of Playwright and Chrome, with all requests offline.
# --extra includes a fourth, report-only font size. The app itself needs neither.
set -euo pipefail
cd "$(dirname "$0")/.."
out=tmp/ial-print
mkdir -p "$out"
if ! node -e 'require.resolve("playwright")' >/dev/null 2>&1; then
  deps="$HOME/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules"
  if [[ -d "$deps/playwright" ]]; then export NODE_PATH="$deps"; fi
fi
node tests/ial-print.cjs "$@"
swiftc -swift-version 5 -O 物理板书.swiftpm/Core/*.swift tests/ial-print.swift -o "$out/run"
"$out/run" > "$out/results.tsv"
python3 tests/ial-print-report.py "$out/results.tsv"
node <<'JS'
const katex = require('./物理板书.swiftpm/Assets/Web/katex.min.js')
const rows = require('fs').readFileSync('tmp/ial-print/results.tsv','utf8').trim().split('\n').slice(1)
for (const mode of ['yes','no']) {
  let rendered = 0
  for (const row of rows) {
    const [id,size,assist,,,kind,,predicted] = row.split('\t')
    if (assist !== mode || kind !== 'formula') continue
    const html = katex.renderToString(predicted, {
      throwOnError:true, trust:false, strict:'ignore', output:'html', maxExpand:180, maxSize:6
    })
    if (!html || html.includes('katex-error')) throw Error(id + ' ' + size)
    rendered++
  }
  console.log('Rendered',rendered,'model predictions, assistance=' + mode)
}
JS

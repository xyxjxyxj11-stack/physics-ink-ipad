#!/bin/zsh
# Synthetic fragments only. Also parse every accepted expression with the
# exact bundled KaTeX used for offline display.
set -euo pipefail
cd "$(dirname "$0")/.."
dir="$(mktemp -d)"
trap 'rm -rf -- "$dir"' EXIT
swiftc -swift-version 5 物理板书.swiftpm/Core/*.swift tests/science-style.swift -o "$dir/probe"
"$dir/probe" "$dir/examples.json"
node - "$dir/examples.json" <<'JS'
const fs = require('fs')
const katex = require('./物理板书.swiftpm/Assets/Web/katex.min.js')
const expressions = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'))
for (const expression of expressions) {
    const html = katex.renderToString('\\displaystyle ' + expression,
        {output: 'html', throwOnError: true, trust: false, strict: 'ignore', maxExpand: 180})
    if (!html.includes('katex-html') || html.includes('katex-error')) throw new Error(expression)
}
console.log('PASS', expressions.length, 'bundled KaTeX display examples')
JS

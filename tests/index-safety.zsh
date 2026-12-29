#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp/work
python3 tests/book-audit.py
swiftc -swift-version 5 物理板书.swiftpm/Core/*.swift tests/index-safety.swift -o tmp/work/index-safety
tmp/work/index-safety
node - <<'JS'
const math=require('./物理板书.swiftpm/Assets/Web/katex.min.js')
const list=require('./物理板书.swiftpm/Assets/Edexcel.json')
let count=0
for (const item of list) for (const tex of [item.tex,...item.aliases]) {
  const html=math.renderToString(tex,{throwOnError:true,strict:'ignore',trust:false,output:'html',maxExpand:180,maxSize:6})
  if (!html || html.includes('katex-error')) throw new Error(item.id)
  ++count
}
console.log('PASS local KaTeX',count,'formula renderings')
JS

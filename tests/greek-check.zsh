#!/bin/zsh
# macOS, Xcode, local model bundle, Node and the app's own KaTeX. No network.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp/greek
core=(物理板书.swiftpm/Core/{InkImage,Recognition}.swift)
symbols=物理板书.swiftpm/Core/GreekSymbols.swift
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
xcrun --sdk iphoneos swiftc -swift-version 5 -typecheck -parse-as-library \
  -module-name GreekCheck -sdk "$sdk" -target arm64-apple-ios18.0 "$core[@]" "$symbols"
swiftc -O -swift-version 5 -DGENERATE_GREEK "$core[@]" tests/greek-{fixture,pen}.swift -o tmp/greek/fixture
swiftc -O -swift-version 5 -DGREEK_METRICS "$core[@]" "$symbols" tests/greek-{fixture,eval}.swift -o tmp/greek/eval
# The broad suite includes reference faces. Run --outside for a separate
# sample without the outline references used in either matching pass.
faces=(Verdana CourierNewPSMT ChalkboardSE-Regular BradleyHandITCTT-Bold
       HelveticaNeue-Medium Georgia)
if [[ "$*" != *--outside* ]]; then
  faces+=(Georgia-Italic Palatino-Italic STIXGeneral-Italic Baskerville-Italic HelveticaNeue)
fi
tmp/greek/fixture "$faces[@]" >tmp/greek/results.tsv
tmp/greek/fixture --pen >tmp/greek/pen.tsv
tmp/greek/eval >tmp/greek/eval.tsv
tail -2 tmp/greek/eval.tsv
tmp/greek/eval --pen >tmp/greek/pen-eval.tsv
tail -2 tmp/greek/pen-eval.tsv
node <<'NODE'
const katex=require("./物理板书.swiftpm/Assets/Web/katex.min.js")
const symbols=require("./tmp/greek/palette.json")
for(const tex of symbols) {
  const result=katex.renderToString(tex,{throwOnError:true,trust:false,strict:"error"})
  if(!result.includes("katex-html")) throw Error(tex)
}
console.log(symbols.length,"Greek commands rendered by bundled KaTeX")
NODE

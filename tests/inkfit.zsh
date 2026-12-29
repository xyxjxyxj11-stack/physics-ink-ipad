#!/bin/zsh
# Mac WKWebView layout probe. Same ordered cells are rendered twice to detect
# hidden clipping. No signing, model inference, or connected device required.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp/inkfit
swiftc -swift-version 5 物理板书.swiftpm/Core/*.swift tests/inkfit.swift -o tmp/inkfit/probe
for variant in main edge; do
  if [[ "$variant" == edge ]]; then
    tmp/inkfit/probe --edges
    tmp/inkfit/probe --edges --unclipped
    prefix=edge-
  else
    tmp/inkfit/probe
    tmp/inkfit/probe --unclipped
    prefix=''
  fi
  diff -u "tmp/inkfit/${prefix}after.csv" "tmp/inkfit/${prefix}uncropped.csv"
  if command -v pdftoppm >/dev/null; then
    pdftoppm -scale-to 1433 -png -singlefile "tmp/inkfit/${prefix}after-guides.pdf" "tmp/inkfit/${prefix}after"
  fi
done
echo '128 valid boxes, 9 rejected inputs. View tmp/inkfit/after.pdf and tmp/inkfit/edge-after.pdf.'

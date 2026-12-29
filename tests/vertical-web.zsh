#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp/vertical-web
swiftc -swift-version 5 物理板书.swiftpm/Core/*.swift tests/vertical-web.swift -o tmp/vertical-web/probe
tmp/vertical-web/probe
if command -v pdftoppm >/dev/null; then
  pdftoppm -scale-to 1350 -png -singlefile tmp/vertical-web/vertical-guides.pdf tmp/vertical-web/proof
fi

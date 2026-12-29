#!/bin/zsh
# All inputs are glyph outlines or strokes drawn in this test.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp/mixed-page
core=(物理板书.swiftpm/Core/*.swift)
if [[ ! -e 物理板书.swiftpm/Core/WritingAids.swift && -f tmp/personal-ink/WritingAids.swift ]]; then
  core+=(tmp/personal-ink/WritingAids.swift)
fi
swiftc -swift-version 5 -O "$core[@]" tests/greek-fixture.swift tests/mixed-page.swift -o tmp/mixed-page/run
exec tmp/mixed-page/run "$@"

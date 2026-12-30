#!/bin/zsh
# Local, unsigned macOS test. No user drawings, installed app, network or device.
# zsh tests/free-formulas.zsh --report
# Add --extended for 15 new shapes and three source resolutions.
# Use --challenge alone for 15 fixed formulas at 3x and 1.5x, without controls.
# Add --emit-only to export source PNGs and PDFs without invoking recognition.
# Omit --report to return nonzero for semantic failures and unsafe negatives.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
out="$root/tmp/free-formulas"
mkdir -p "$out/home" "$out/build"
inputs=( "$root"/物理板书.swiftpm/Core/*.swift "$root/tests/free-formulas.swift" )
bin="$out/build/free-formulas"
for input in "$inputs[@]" "$root/tests/free-formulas.zsh"; do
  if [[ ! -x "$bin" || "$input" -nt "$bin" ]]; then
    nice -n 10 swiftc -j 2 -swift-version 5 -parse-as-library "${inputs[@]}" -o "$bin"
    break
  fi
done
env HOME="$out/home" CFFIXED_USER_HOME="$out/home" TMPDIR="$out/home/" \
  nice -n 10 "$bin" "$@"

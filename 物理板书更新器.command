#!/bin/zsh
# Keep this window open to check for tagged iPad updates on the paired device.
set -eu
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
cd "$(dirname "$0")"
exec python3 tools/usb_updates.py --watch

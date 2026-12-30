#!/bin/zsh
# 仅在用户手动打开时执行。只接触已配对的目标 iPad 和本应用。
set -euo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
umask 077
cd "$(dirname "$0")"
if [[ "$#" -gt 1 || ( "$#" -eq 1 && "$1" != "--check" && "$1" != "--prepared" ) ]]; then
  echo '选项仅支持 --check（只检查）或 --prepared（使用当前签名包）。'
  exit 2
fi
if [[ "$*" != "--check" ]]; then
  if ! python3 tools/ipad_status.py --usb; then
    echo '请用数据线连接已配对的 iPad，必要时解锁以允许 USB 访问。不会卸载原应用。'
    exit 1
  fi
fi
if [[ -z "$*" ]]; then
  echo '正在使用 Xcode 和原个人团队重新构建，请保持 Mac 联网。'
  ./tools/build.zsh --generic
fi
base="$PWD/tmp/derived/Build/Products/Release-iphoneos/PhysicsInk.app"
if [[ ! -d "$base" ]]; then
  echo '没有找到已构建的应用，请先运行 tools/build.zsh --generic。'
  exit 2
fi
stage=$(mktemp -d -t PhysicsInkStage)
trap 'if [[ -n "$stage" && -d "$stage" ]]; then /bin/rm -rf "$stage"; fi' EXIT
app="$stage/PhysicsInk.app"
/usr/bin/ditto --norsrc --noextattr "$base" "$app"
echo '正在核对签名、目标设备和有效期。'
./tools/paired-install.sh --check "$app"
if [[ "$*" == "--check" ]]; then exit 0; fi
# Re-signing the same build is intentional. A downloaded release must never
# be replaced by an older local checkout during a renewal.
python3 - "$app" <<'PY'
import plistlib, re, subprocess, sys
from pathlib import Path
current=subprocess.check_output(['./tools/paired-install.sh','--status'],text=True).strip()
signed=plistlib.loads((Path(sys.argv[1])/'Info.plist').read_bytes())
bundle=signed['CFBundleIdentifier']
if current!=bundle+' not installed':
    m=re.fullmatch(re.escape(bundle)+r' installed\s+[\d.]+\s+build ([1-9]\d*)',current)
    if not m:sys.exit('无法确认设备上的版本，已保留原应用。')
    if int(m[1])>int(signed['CFBundleVersion']):
        sys.exit('iPad 上的版本更新，请先同步本机工程。已取消降级。')
PY
# Use the Apple path when its development services are ready. The normal USB
# development install below verifies the same app, provisioning team and UDID.
done_install=0
if python3 tools/ipad_status.py | grep -q "'ddiServicesAvailable': True"; then
  if xcrun devicectl device install app --device "$(python3 tools/ipad_status.py --udid)" --timeout 70 "$app" >tmp/work/install.log 2>&1; then
    done_install=1
  fi
fi
if [[ $done_install == 0 ]]; then
  ./tools/paired-install.sh --install "$app"
fi
./tools/paired-install.sh --status
echo '完成。请在 iPad 上打开深绿色 v₀ 图标「书圣模拟器」。'

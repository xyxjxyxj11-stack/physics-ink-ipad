#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
mkdir -p tmp/work
python3 tools/check_fonts.py 物理板书.swiftpm
if [[ ! -f LocalSigning.xcconfig ]]; then touch LocalSigning.xcconfig; fi
target='generic/platform=iOS'
typeset -a cfg
if [[ "$*" == *"--unsigned"* ]]; then
  cfg+=(CODE_SIGNING_ALLOWED=NO)
else
  team=$(python3 tools/ipad_status.py --team)
  [[ -n "$team" ]] || { echo '请在 Xcode 打开 PhysicsInk.xcodeproj，选择自己的个人团队和这台 iPad。'; exit 2; }
  cfg+=("DEVELOPMENT_TEAM=$team" -allowProvisioningUpdates -allowProvisioningDeviceRegistration)
  if [[ "$*" != *"--generic"* ]];then
     device=$(python3 tools/ipad_status.py --udid)
     [[ -n "$device" ]] || { echo '未找到目标 iPad'; exit 2; }
     target="platform=iOS,id=$device"
  fi
fi
xcodebuild -project PhysicsInk.xcodeproj -scheme PhysicsInk -configuration Release \
 -derivedDataPath "$PWD/tmp/derived" -destination "$target" -destination-timeout 20 \
 "$cfg[@]" build >tmp/work/build.log 2>&1 || {
   grep -E 'error:|BUILD FAILED|[Ee]rror [Dd]omain|failed to|^xcodebuild:|Ineligible destinations' tmp/work/build.log | cut -c1-380 | tail -25
   exit 1
 }
python3 tools/check_fonts.py tmp/derived/Build/Products/Release-iphoneos/PhysicsInk.app
echo "构建完成"
du -sh tmp/derived/Build/Products/Release-iphoneos/PhysicsInk.app

#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
mkdir -p tmp/work
target='generic/platform=iOS'
typeset -a cfg
if [[ "$*" == *"--unsigned"* ]]; then
  cfg+=(CODE_SIGNING_ALLOWED=NO)
else
  team=$(python3 tools/ipad_status.py --team)
  [[ -n "$team" ]] || { echo 'Xcode 里没有匹配的个人开发团队'; exit 2; }
  cfg+=("DEVELOPMENT_TEAM=$team" -allowProvisioningUpdates -allowProvisioningDeviceRegistration)
  if [[ "$*" != *"--generic"* ]];then
     device=$(python3 tools/ipad_status.py --udid)
     [[ -n "$device" ]] || { echo '未找到目标 iPad'; exit 2; }
     target="platform=iOS,id=$device"
  fi
fi
xcodebuild -project PhysicsInk.xcodeproj -scheme PhysicsInk -configuration Release \
 -derivedDataPath "$PWD/tmp/derived" -destination "$target" -destination-timeout 180 \
 "$cfg[@]" build >tmp/work/build.log 2>&1 || {
   grep -E 'error:|BUILD FAILED|[Ee]rror [Dd]omain|failed to|^xcodebuild:|Ineligible destinations' tmp/work/build.log | cut -c1-380 | tail -25
   exit 1
 }
echo "构建完成"
du -sh tmp/derived/Build/Products/Release-iphoneos/PhysicsInk.app

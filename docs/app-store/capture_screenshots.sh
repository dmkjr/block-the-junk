#!/bin/zsh
# Runs AppStoreScreenshotTests on the App Store screenshot simulators and exports PNGs into docs/app-store/screenshots/<device>/.
set -euo pipefail
source ~/.config/sitekings/ios-build.env
ROOT=${0:A:h:h:h}
OUT=$ROOT/docs/app-store/screenshots
WORK=$(mktemp -d)
cd $ROOT
xcodegen generate >/dev/null
for pair in "iphone-6.9:iPhone 17 Pro Max" "ipad-13:iPad Pro 13-inch (M5)"; do
  slug=${pair%%:*}; dev=${pair#*:}
  xcrun simctl boot "$dev" 2>/dev/null || true
  xcrun simctl status_bar "$dev" override --time "9:41" --dataNetwork wifi --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
  rb=$WORK/$slug.xcresult
  xcodebuild test -project ReportTheJunk.xcodeproj -scheme ReportTheJunk \
    -destination "platform=iOS Simulator,name=$dev" \
    -only-testing:ReportTheJunkUITests/AppStoreScreenshotTests -resultBundlePath $rb -quiet
  rm -rf $OUT/$slug && mkdir -p $OUT/$slug
  xcrun xcresulttool export attachments --path $rb --output-path $WORK/$slug-att >/dev/null
  python3 - "$WORK/$slug-att" "$OUT/$slug" <<'PY'
import json, shutil, sys, os
src, dst = sys.argv[1], sys.argv[2]
for test in json.load(open(os.path.join(src, "manifest.json"))):
    for a in test.get("attachments", []):
        name = a.get("suggestedHumanReadableName", "")
        stem = name.split("_")[0]
        if stem[:2].isdigit():
            shutil.copy(os.path.join(src, a["exportedFileName"]), os.path.join(dst, stem + ".png"))
PY
  ls $OUT/$slug
done

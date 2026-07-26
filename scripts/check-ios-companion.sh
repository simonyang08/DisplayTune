#!/bin/zsh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$ROOT_DIR/iOSCompanion/DisplayTuneCamera.xcodeproj"
INFO_PLIST="$ROOT_DIR/iOSCompanion/DisplayTuneCamera/Info.plist"
SCHEME="$PROJECT/xcshareddata/xcschemes/DisplayTuneCamera.xcscheme"

cd "$ROOT_DIR"

echo "==> iPhone companion Swift syntax"
swiftc -frontend -parse \
    iOSCompanion/DisplayTuneCamera/*.swift \
    Sources/DisplayTuneCameraProtocol/*.swift

echo "==> iPhone companion project metadata"
plutil -lint "$INFO_PLIST"
plutil -lint "$PROJECT/project.pbxproj"
xmllint --noout "$SCHEME"
test "$(/usr/libexec/PlistBuddy -c 'Print :NSBonjourServices:0' "$INFO_PLIST")" = "_displaytune-cam._tcp"
test "$(/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$INFO_PLIST" 2>/dev/null || true)" = ""

if xcodebuild -version >/dev/null 2>&1; then
    echo "==> iPhone companion simulator build"
    xcodebuild \
        -project "$PROJECT" \
        -scheme DisplayTuneCamera \
        -configuration Debug \
        -destination "generic/platform=iOS Simulator" \
        -derivedDataPath "$ROOT_DIR/.build/ios-derived-data" \
        CODE_SIGNING_ALLOWED=NO \
        build
else
    echo "==> Full Xcode unavailable; simulator build skipped after syntax/project checks"
fi

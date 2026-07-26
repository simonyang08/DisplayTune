#!/bin/zsh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="DisplayTune"
APP_VERSION="${APP_VERSION:-0.8.0}"
APP_BUILD="${APP_BUILD:-13}"
BUNDLE_IDENTIFIER="${BUNDLE_IDENTIFIER:-local.superagent.DisplayTune}"
MIN_MACOS_VERSION="${MIN_MACOS_VERSION:-13.0}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
BUILD_DIR="$ROOT_DIR/.build/release"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

cd "$ROOT_DIR"
swift build -c release

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BUILD_DIR/$APP_NAME" "$MACOS_DIR/$APP_NAME"

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>DisplayTune</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_IDENTIFIER}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>DisplayTune</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${APP_BUILD}</string>
    <key>LSMinimumSystemVersion</key>
    <string>${MIN_MACOS_VERSION}</string>
    <key>LSMultipleInstancesProhibited</key>
    <true/>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSCameraUsageDescription</key>
    <string>DisplayTune 使用 iPhone 或外接摄像头测量显示器测试色块，以辅助匹配白点、灰阶和色彩。</string>
    <key>NSCameraUseContinuityCameraDeviceType</key>
    <true/>
    <key>NSLocalNetworkUsageDescription</key>
    <string>DisplayTune 使用本地网络连接 iPhone TrueDepth 配套应用。</string>
    <key>NSBonjourServices</key>
    <array>
        <string>_displaytune-cam._tcp</string>
    </array>
</dict>
</plist>
PLIST

codesign_args=(--force --deep --sign "$SIGN_IDENTITY")
if [[ "$SIGN_IDENTITY" != "-" ]]; then
    codesign_args+=(--options runtime --timestamp)
fi
codesign "${codesign_args[@]}" "$APP_DIR"

echo "Built: $APP_DIR"
echo "Version: $APP_VERSION ($APP_BUILD)"
echo "Bundle ID: $BUNDLE_IDENTIFIER"
echo "Signature: $SIGN_IDENTITY"

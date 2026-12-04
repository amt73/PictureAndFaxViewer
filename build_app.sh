#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

echo "Building PictureAndFaxViewer (release)..."
CLANG_MODULE_CACHE_PATH=/tmp/clang-cache swift build -c release --disable-sandbox -Xswiftc -module-cache-path -Xswiftc /tmp/swift-module-cache

APP_NAME="Picture & Fax Viewer.app"
BUILD_DIR="build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp ".build/release/PictureAndFaxViewer" "$MACOS_DIR/PictureAndFaxViewer"
if [ -f "Resources/AppIcon.icns" ]; then
    cp "Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

cat > "$CONTENTS/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Picture &amp; Fax Viewer</string>
    <key>CFBundleDisplayName</key>
    <string>Windows Picture and Fax Viewer</string>
    <key>CFBundleIdentifier</key>
    <string>com.sony.PictureAndFaxViewer</string>
    <key>CFBundleVersion</key>
    <string>2.1.0</string>
    <key>CFBundleShortVersionString</key>
    <string>2.1.0</string>
    <key>CFBundleExecutable</key>
    <string>PictureAndFaxViewer</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Images and Fax Documents</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.image</string>
                <string>public.tiff</string>
                <string>public.jpeg</string>
                <string>public.png</string>
                <string>com.compuserve.gif</string>
                <string>com.microsoft.bmp</string>
                <string>public.heic</string>
                <string>org.webmproject.webp</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

echo "Signing app bundle..."
xattr -cr "$APP_BUNDLE"
SIGN_ID="${SIGN_IDENTITY:--}"
codesign --force --deep --sign "$SIGN_ID" "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

echo "Successfully created: $APP_BUNDLE"

DMG_PATH="$BUILD_DIR/PictureAndFaxViewer.dmg"
DMG_STAGING="/tmp/pafv_dmg_staging"
rm -rf "$DMG_STAGING" "$DMG_PATH"
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

echo "Creating shareable DMG at $DMG_PATH..."
hdiutil create -volname "Picture & Fax Viewer" -srcfolder "$DMG_STAGING" -ov -format UDZO "$DMG_PATH" >/dev/null
rm -rf "$DMG_STAGING"

echo "Successfully created: $DMG_PATH"

#!/bin/bash
set -e

echo "============================================="
echo "   Building MacTranslate macOS Application   "
echo "============================================="

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"

APP_NAME="MacTranslate"
APP_BUNDLE="${APP_NAME}.app"
DMG_NAME="${APP_NAME}.dmg"

if [ -z "${APP_VERSION:-}" ]; then
    APP_VERSION="$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)"
fi
APP_VERSION="${APP_VERSION#v}"
if [ -z "$APP_VERSION" ] || ! [[ "$APP_VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
    APP_VERSION="1.0.7"
fi

echo "Building version: ${APP_VERSION}"

echo "1. Compiling Release Binary..."
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)"
RELEASE_BIN="${BIN_PATH}/${APP_NAME}"
if [ ! -f "$RELEASE_BIN" ]; then
    RELEASE_BIN="$(find .build -type f -name "${APP_NAME}" -perm +111 2>/dev/null | grep -i release | head -n 1)"
fi
if [ -z "$RELEASE_BIN" ] || [ ! -f "$RELEASE_BIN" ]; then
    echo "Error: Release binary not found for ${APP_NAME}"
    exit 1
fi

echo "2. Creating App Bundle Structure..."
rm -rf "$APP_BUNDLE"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cp "$RELEASE_BIN" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

if [ -f "AppIcon.icns" ]; then
    cp "AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
fi

echo "3. Writing Info.plist..."
cat << EOF > "${APP_BUNDLE}/Contents/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>MacTranslate</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.mactranslate.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>MacTranslate</string>
    <key>CFBundleDisplayName</key>
    <string>MacTranslate</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 MacTranslate. All rights reserved.</string>
    <key>NSServices</key>
    <array>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>Translate with MacTranslate</string>
            </dict>
            <key>NSMessage</key>
            <string>translateSelectionService</string>
            <key>NSPortName</key>
            <string>MacTranslate</string>
            <key>NSSendTypes</key>
            <array>
                <string>NSStringPboardType</string>
                <string>public.utf8-plain-text</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

echo "✓ ${APP_BUNDLE} created successfully!"

echo "3.1. Signing and Cleaning App Bundle..."
xattr -cr "${APP_BUNDLE}"
if [ -n "${DEVELOPER_ID:-}" ]; then
    echo "Signing with Developer ID: ${DEVELOPER_ID}"
    codesign --force --deep --options runtime --timestamp --sign "${DEVELOPER_ID}" "${APP_BUNDLE}"
else
    echo "DEVELOPER_ID not set — using ad-hoc signing for local build."
    codesign --force --deep --sign - "${APP_BUNDLE}"
fi

echo "4. Packaging Application..."
ZIP_NAME="${APP_NAME}.zip"
rm -f "${ZIP_NAME}"
zip -r -y -X "${ZIP_NAME}" "${APP_BUNDLE}"
echo "✓ ${ZIP_NAME} created successfully!"

echo "Packaging into ${DMG_NAME}..."
DMG_STAGING="${PROJECT_DIR}/.dmg_staging"
rm -rf "${DMG_STAGING}"
mkdir -p "${DMG_STAGING}"
cp -R "${APP_BUNDLE}" "${DMG_STAGING}/"
ln -s /Applications "${DMG_STAGING}/Applications" || true

# Strip file flags and extended attributes
chflags -R nouchg "${DMG_STAGING}" "${APP_BUNDLE}" 2>/dev/null || true
xattr -rc "${DMG_STAGING}" "${APP_BUNDLE}" 2>/dev/null || true
hdiutil detach "/Volumes/${APP_NAME}" -force 2>/dev/null || true

rm -f "${DMG_NAME}"
sync

# Attempt with Applications shortcut first; fallback directly to APP_BUNDLE
set +e
hdiutil create -volname "${APP_NAME}" -srcfolder "${DMG_STAGING}" -ov -format UDZO "${DMG_NAME}" 2>/dev/null
DMG_STATUS=$?
set -e

if [ $DMG_STATUS -ne 0 ] || [ ! -f "${DMG_NAME}" ]; then
    echo "Staging folder packaging returned $DMG_STATUS; building DMG directly from app bundle..."
    rm -f "${DMG_NAME}"
    hdiutil create -volname "${APP_NAME}" -srcfolder "${APP_BUNDLE}" -ov -format UDZO "${DMG_NAME}"
fi

rm -rf "${DMG_STAGING}"

if [ -n "${DEVELOPER_ID:-}" ]; then
    codesign --force --timestamp --sign "${DEVELOPER_ID}" "${DMG_NAME}"
    if [ -n "${NOTARY_PROFILE:-}" ]; then
        echo "5. Submitting ${DMG_NAME} for Apple Notarization (profile: ${NOTARY_PROFILE})..."
        xcrun notarytool submit "${DMG_NAME}" --keychain-profile "${NOTARY_PROFILE}" --wait
        xcrun stapler staple "${DMG_NAME}"
        echo "✓ Notarized and stapled ${DMG_NAME}"
    else
        echo "Note: Set NOTARY_PROFILE to automatically notarize and staple ${DMG_NAME}."
    fi
fi

echo "============================================="
echo "  SUCCESS! MacTranslate Application Ready!"
echo "  - Bundle: ${PROJECT_DIR}/${APP_BUNDLE}"
echo "  - DMG:    ${PROJECT_DIR}/${DMG_NAME}"
echo "  - ZIP:    ${PROJECT_DIR}/${ZIP_NAME}"
echo "============================================="

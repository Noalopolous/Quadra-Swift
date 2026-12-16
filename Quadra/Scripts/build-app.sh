#!/bin/zsh
# Builds a release binary and wraps it in Quadra.app (in ./build).
# Optional settings:
#   VERSION=1.1     the version number shown in About (default 1.0)
#   UNIVERSAL=1     build for both Apple silicon and Intel Macs (needs full Xcode)
set -e
cd "$(dirname "$0")/.."
VERSION=${VERSION:-1.0}
BUILD_NUMBER=${BUILD_NUMBER:-1}
ARCH_FLAGS=()
[ "$UNIVERSAL" = "1" ] && ARCH_FLAGS=(--arch arm64 --arch x86_64)
swift build -c release --product Quadra "${ARCH_FLAGS[@]}"
BIN_DIR=$(swift build -c release --product Quadra "${ARCH_FLAGS[@]}" --show-bin-path)
APP=build/Quadra.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp "$BIN_DIR/Quadra" $APP/Contents/MacOS/Quadra
[ -f Resources/AppIcon.icns ] && [ -f Resources/Logo.png ] || { swift Scripts/make-icon.swift "$PWD" && iconutil -c icns .build/AppIcon.iconset -o Resources/AppIcon.icns; }
cp Resources/AppIcon.icns $APP/Contents/Resources/AppIcon.icns
cp Resources/Logo.png $APP/Contents/Resources/Logo.png
cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Quadra</string>
  <key>CFBundleDisplayName</key><string>Quadra</string>
  <key>CFBundleIdentifier</key><string>local.claudecalc</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>Quadra</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.education</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSUIElement</key><true/>
  <key>NSServices</key>
  <array>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Quadra: Replace with Answer</string></dict>
      <key>NSMessage</key><string>replaceWithAnswer</string>
      <key>NSPortName</key><string>Quadra</string>
      <key>NSSendTypes</key><array><string>public.utf8-plain-text</string><string>NSStringPboardType</string></array>
      <key>NSReturnTypes</key><array><string>public.utf8-plain-text</string><string>NSStringPboardType</string></array>
      <key>NSRequiredContext</key><dict/>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Quadra: Append Answer</string></dict>
      <key>NSMessage</key><string>appendAnswer</string>
      <key>NSPortName</key><string>Quadra</string>
      <key>NSSendTypes</key><array><string>public.utf8-plain-text</string><string>NSStringPboardType</string></array>
      <key>NSReturnTypes</key><array><string>public.utf8-plain-text</string><string>NSStringPboardType</string></array>
      <key>NSRequiredContext</key><dict/>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Quadra: Copy Answer</string></dict>
      <key>NSMessage</key><string>copyAnswer</string>
      <key>NSPortName</key><string>Quadra</string>
      <key>NSSendTypes</key><array><string>public.utf8-plain-text</string><string>NSStringPboardType</string></array>
      <key>NSRequiredContext</key><dict/>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Quadra: Open in Quadra</string></dict>
      <key>NSMessage</key><string>openInQuadra</string>
      <key>NSPortName</key><string>Quadra</string>
      <key>NSSendTypes</key><array><string>public.utf8-plain-text</string><string>NSStringPboardType</string></array>
      <key>NSRequiredContext</key><dict/>
    </dict>
  </array>
</dict>
</plist>
PLIST
codesign --force --sign - $APP >/dev/null 2>&1 || true
echo "Built $APP"

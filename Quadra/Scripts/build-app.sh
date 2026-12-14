#!/bin/zsh
# Builds a release binary and wraps it in Quadra.app (in ./build).
set -e
cd "$(dirname "$0")/.."
swift build -c release --product Quadra
APP=build/Quadra.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp .build/release/Quadra $APP/Contents/MacOS/Quadra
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
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.education</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - $APP >/dev/null 2>&1 || true
echo "Built $APP"

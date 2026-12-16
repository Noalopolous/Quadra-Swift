#!/bin/zsh
# Packs build/Quadra.app into build/Quadra.dmg, with a shortcut to Applications
# so people can drag Quadra in. Run Scripts/build-app.sh first.
set -e
cd "$(dirname "$0")/.."
[ -d build/Quadra.app ] || { echo "Run Scripts/build-app.sh first"; exit 1; }
STAGE=build/dmg
rm -rf $STAGE build/Quadra.dmg
mkdir -p $STAGE
cp -R build/Quadra.app $STAGE/
ln -s /Applications $STAGE/Applications
hdiutil create -volname Quadra -srcfolder $STAGE -ov -format UDZO build/Quadra.dmg
rm -rf $STAGE
echo "Built build/Quadra.dmg"

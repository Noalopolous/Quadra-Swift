#!/bin/zsh
# Builds Quadra, installs it in ~/Applications and refreshes the Services menu.
# macOS only lists Services for apps it has registered, so run this after changing NSServices.
set -e
cd "$(dirname "$0")/.."
Scripts/build-app.sh
DEST=~/Applications/Quadra.app
pkill -x Quadra 2>/dev/null || true
mkdir -p ~/Applications
rm -rf $DEST
cp -R build/Quadra.app $DEST
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
$LSREG -u build/Quadra.app 2>/dev/null || true   # one copy only, so Services launch the installed one
$LSREG -f $DEST
/System/Library/CoreServices/pbs -flush
/System/Library/CoreServices/pbs -update
echo "Installed $DEST and refreshed Services"

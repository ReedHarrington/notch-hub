#!/bin/sh
# Builds the app, puts it in Applications and opens it. Run again to update.
set -eu
cd "$(dirname "$0")/.."
./scripts/build-app.sh
if pgrep -xq NotchHub; then
    osascript -e 'tell application id "local.notchhub" to quit'
    tries=0
    while pgrep -xq NotchHub; do
        tries=$((tries + 1))
        [ "$tries" -lt 40 ] || { echo "Notch Hub did not quit" >&2; exit 1; }
        sleep 0.25
    done
fi
rsync -a --delete "dist/Notch Hub.app/" "/Applications/Notch Hub.app/"
# With a second copy around, macOS may open that one at login.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/dist/Notch Hub.app" || true
rm -rf "dist/Notch Hub.app"
# macOS refuses to reopen an app for a moment after it quits.
open "/Applications/Notch Hub.app" 2>/dev/null || { sleep 2; open "/Applications/Notch Hub.app"; }
echo "Installed in Applications"

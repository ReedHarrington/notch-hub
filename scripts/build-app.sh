#!/bin/sh
# Builds "dist/Notch Hub.app". Needs only Apple's Command Line Tools.
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product NotchHub
swift build -c release --product ClaudeStatus
swift build -c release --product MediaBridge
bin=$(swift build -c release --show-bin-path)
app="dist/Notch Hub.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers" "$app/Contents/Frameworks"
cp -f Resources/AppIcon.icns "Resources/Notch Health.plist" "$app/Contents/Resources/"
cp -f "$bin/NotchHub" "$app/Contents/MacOS/"
cp -f "$bin/ClaudeStatus" "$app/Contents/Helpers/claude-status"
cp -f "$bin/libMediaBridge.dylib" "$app/Contents/Frameworks/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Notch Hub</string>
<key>CFBundleIdentifier</key><string>local.notchhub</string>
<key>CFBundleExecutable</key><string>NotchHub</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Notch Hub gets your Health numbers from your iPhone over your Wi-Fi.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Notch Hub shows your next events. It never changes your calendar.</string>
<key>NSCameraUsageDescription</key><string>Notch Hub shows you a mirror. Nothing is recorded or sent.</string>
<key>NSRemindersFullAccessUsageDescription</key><string>Notch Hub shows your reminders and ticks one off when you click it.</string>
<key>NSDesktopFolderUsageDescription</key><string>Notch Hub copies each new screenshot and keeps it in the notch.</string>
<key>NSMicrophoneUsageDescription</key><string>Notch Hub writes down what you say, and records meetings when you press record. The sound stays on this Mac.</string>
<key>NSAudioCaptureUsageDescription</key><string>Notch Hub records the other people in a call when you press record. The sound stays on this Mac.</string>
<key>NSDocumentsFolderUsageDescription</key><string>Notch Hub puts the notes you send to Claude in your notes project.</string>
<key>NSLocationWhenInUseUsageDescription</key><string>Notch Hub shows the weather where you are. Only your rough area is sent, to Open-Meteo.</string>
<key>NSLocationUsageDescription</key><string>Notch Hub shows the weather where you are. Only your rough area is sent, to Open-Meteo.</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
# With the certificate from make-certificate.sh, macOS keeps the app's permissions after an update.
signer="Notch Hub Local Signing"
if ! security find-certificate -c "$signer" >/dev/null 2>&1; then
    signer=-
    echo "Signed without a certificate, so macOS will ask for permissions again. See scripts/make-certificate.sh" >&2
fi
codesign --force --sign "$signer" "$app/Contents/Frameworks/libMediaBridge.dylib"
codesign --force --sign "$signer" "$app/Contents/Helpers/claude-status"
codesign --force --sign "$signer" "$app"
echo "Built $app"

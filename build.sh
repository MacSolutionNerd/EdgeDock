#!/bin/zsh
# Builds EdgeDock.app next to this script. No Xcode project needed.
set -e
cd "${0:A:h}"
APP=EdgeDock.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
# Universal binary: runs natively on Apple Silicon and Intel Macs.
TMP=$(mktemp -d)
for ARCH in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 -target $ARCH-apple-macos13.0 main.swift -o $TMP/EdgeDock-$ARCH
done
lipo -create $TMP/EdgeDock-arm64 $TMP/EdgeDock-x86_64 -output $APP/Contents/MacOS/EdgeDock
rm -rf $TMP
cat > $APP/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>EdgeDock</string>
  <key>CFBundleIdentifier</key><string>io.github.dogaceroglu.edgedock</string>
  <key>CFBundleExecutable</key><string>EdgeDock</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>NSAppleEventsUsageDescription</key><string>EdgeDock asks Finder to empty the Trash when you choose Empty Trash, just like the Dock does.</string>
</dict></plist>
PLIST
cp AppIcon.icns $APP/Contents/Resources/AppIcon.icns
# Signing. macOS ties Accessibility access to how an app is signed. An ad-hoc signature changes
# with every build, so every rebuild would lose the permission. A certificate keeps it: the
# requirement becomes "this identifier and this certificate", the same for every build.
# The certificate lives in its own keychain outside the project (never in the repo). Without it
# (anyone else building from source) the build is signed ad-hoc and still runs.
SIGN_DIR="$HOME/Library/Application Support/EdgeDock Signing"
if [ -f "$SIGN_DIR/signing.keychain-db" ] && [ -f "$SIGN_DIR/keychain-password" ]; then
  KC="$SIGN_DIR/signing.keychain-db"
  security unlock-keychain -p "$(cat "$SIGN_DIR/keychain-password")" "$KC"
  # codesign only finds private keys in keychains on the search list, so add it just for this
  # step and put the list back afterwards, even if signing fails.
  OLD_LIST=()
  while IFS= read -r k; do k="${k#"${k%%[![:space:]]*}"}"; OLD_LIST+=("${k//\"/}"); done < <(security list-keychains -d user)
  restore_list() { security list-keychains -d user -s "${OLD_LIST[@]}"; }
  trap restore_list EXIT
  security list-keychains -d user -s "${OLD_LIST[@]}" "$KC"
  codesign --force --keychain "$KC" --sign "EdgeDock Local Signing" $APP
  restore_list; trap - EXIT
else
  codesign --force --sign - $APP
fi
echo "Built $PWD/$APP"

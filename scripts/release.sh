#!/bin/sh
# Builds a Glyo release: universal, signed with Developer ID, notarized and stapled, as a DMG plus a signed
# Sparkle appcast. Apart from sending the build to Apple's notary service, it never uploads, pushes or publishes; docs/releasing.md lists those steps.
#
#   scripts/release.sh          full release (needs the Developer ID certificate, Xcode signed in to your Apple
#                               account, and the Sparkle key; see docs/releasing.md). Xcode notarizes the app.
#                               If the optional "glyo-notary" notarytool profile exists, the DMG is notarized too.
#   scripts/release.sh --dry    same build and checks, signed with Apple Development, no notarizing or appcast
#
# Optional: APPCAST=path/to/current/appcast.xml adds the new version to the existing feed instead of starting one.
set -eu
cd "$(dirname "$0")/.."

DRY=0
[ "${1:-}" = "--dry" ] && DRY=1
OUT=build/release
DERIVED=build/ReleaseDerivedData
ARCHIVE=$OUT/Glyo.xcarchive
NOTARY_PROFILE=glyo-notary
REPO=foreignerfromjupiter/glyo

step() { printf '\n==> %s\n' "$1"; }
fail() { printf '\nRelease stopped: %s\n' "$1" >&2; exit 1; }

VERSION=$(sed -n 's/^MARKETING_VERSION = //p' Config/Glyo.xcconfig)
BUILD=$(sed -n 's/^CURRENT_PROJECT_VERSION = //p' Config/Glyo.xcconfig)
TEAM=$(sed -n 's/^DEVELOPMENT_TEAM = //p' Config/Signing.xcconfig 2>/dev/null || true)
[ -n "$VERSION" ] || fail "no MARKETING_VERSION in Config/Glyo.xcconfig"
[ -n "$TEAM" ] || fail "no DEVELOPMENT_TEAM; run scripts/setup-signing.sh"
if [ $DRY = 1 ]; then IDENTITY="Apple Development"; else IDENTITY="Developer ID Application"; fi
DMG=$OUT/Glyo-$VERSION.dmg

if [ $DRY = 0 ]; then
  step "Preflight"
  security find-identity -v -p codesigning | grep -q "Developer ID Application" \
    || fail "no Developer ID Application certificate in your keychain (docs/releasing.md, step 1)"
  grep -q '^GLYO_SPARKLE_PUBLIC_KEY = .' Config/Glyo.xcconfig \
    || fail "GLYO_SPARKLE_PUBLIC_KEY is empty in Config/Glyo.xcconfig (docs/releasing.md, step 3)"
fi

rm -rf "$OUT"
mkdir -p "$OUT"

step "Archive Glyo $VERSION ($BUILD), Release, Apple Silicon + Intel"
xcodegen generate --quiet
xcodebuild -project Glyo.xcodeproj -scheme Glyo -configuration Release \
  -destination "generic/platform=macOS" -derivedDataPath "$DERIVED" -archivePath "$ARCHIVE" \
  archive -quiet || fail "the archive build failed (run it without -quiet in the command above to see why)"
APP=$OUT/Glyo.app
if [ $DRY = 1 ]; then
  ditto "$ARCHIVE/Products/Applications/Glyo.app" "$APP"
  step "Sign with $IDENTITY (hardened runtime, secure timestamp)"
  # Sparkle's helpers are signed inside out, then the app, as Sparkle's own docs describe. No --deep.
  SPARKLE=$APP/Contents/Frameworks/Sparkle.framework/Versions/B
  sign() { codesign --force --sign "$IDENTITY" --options runtime --timestamp "$@"; }
  sign "$SPARKLE/XPCServices/Installer.xpc"
  sign --preserve-metadata=entitlements "$SPARKLE/XPCServices/Downloader.xpc"
  sign "$SPARKLE/Autoupdate"
  sign "$SPARKLE/Updater.app"
  sign "$APP/Contents/Frameworks/Sparkle.framework"
  sign --entitlements Config/Glyo.entitlements "$APP"
else
  step "Sign with Developer ID and notarize the app through Xcode (usually a few minutes)"
  # Xcode signs every part (Sparkle's helpers included) and uploads with the account signed in to Xcode.
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist Config/ExportOptions-DeveloperID.plist \
    -exportPath "$OUT/export" -allowProvisioningUpdates > "$OUT/export.log" 2>&1 \
    || { tail -20 "$OUT/export.log"; fail "Xcode couldn't sign or upload the app (is Xcode signed in? Settings → Accounts)"; }
  TRIES=0
  until xcodebuild -exportNotarizedApp -archivePath "$ARCHIVE" -exportPath "$OUT/notarized" > "$OUT/notarized.log" 2>&1; do
    TRIES=$((TRIES + 1))
    [ $TRIES -lt 60 ] || { tail -20 "$OUT/notarized.log"; fail "Apple hasn't approved the app after 30 minutes (Xcode → Organizer shows the status)"; }
    sleep 30
  done
  ditto "$OUT/notarized/Glyo.app" "$APP"
  rm -rf "$OUT/export" "$OUT/notarized"
  xcrun stapler validate "$APP" >/dev/null || fail "the app has no stapled notarization ticket"
  spctl --assess --type execute "$APP" || fail "Gatekeeper rejects the app"
  echo "Notarized and stapled"
fi

step "Check the app"
ARCHS=$(lipo -archs "$APP/Contents/MacOS/Glyo")
case "$ARCHS" in *x86_64*arm64*|*arm64*x86_64*) echo "Architectures: $ARCHS" ;; *) fail "not universal ($ARCHS)" ;; esac
codesign --verify --strict --deep "$APP" || fail "the signature doesn't verify"
INFO=$(codesign -dv --verbose=2 "$APP" 2>&1)
echo "$INFO" | grep -q "flags=.*runtime" || fail "the hardened runtime isn't on"
echo "$INFO" | grep -q "TeamIdentifier=$TEAM" || fail "signed by another team (expected $TEAM)"
[ $DRY = 1 ] || echo "$INFO" | grep -q "Authority=Developer ID Application" || fail "not signed with Developer ID"
codesign -d --entitlements - "$APP" 2>/dev/null | grep -q "automation.apple-events" || fail "the Apple events entitlement is missing"
SHORT=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
[ "$SHORT" = "$VERSION" ] || fail "Info.plist says $SHORT, expected $VERSION"
[ $DRY = 1 ] || [ -n "$(/usr/libexec/PlistBuddy -c 'Print SUPublicEDKey' "$APP/Contents/Info.plist")" ] || fail "the app has no update key"
echo "Signed by $(echo "$INFO" | sed -n 's/^Authority=//p' | head -1), team $TEAM, hardened runtime on"

step "Make the DMG"
STAGE=$OUT/dmg
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/Glyo.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Glyo $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" -quiet || fail "hdiutil couldn't make the DMG"
rm -rf "$STAGE"
codesign --force --sign "$IDENTITY" --timestamp "$DMG"

if [ $DRY = 1 ]; then
  step "Dry run finished"
  echo "$DMG (signed with Apple Development: runs on this Mac only, not notarized)"
  exit 0
fi

if xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
  step "Notarize the DMG too"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait --output-format plist > "$OUT/notary.plist" \
    || fail "couldn't submit the DMG to Apple's notary service"
  STATUS=$(/usr/libexec/PlistBuddy -c "Print status" "$OUT/notary.plist")
  if [ "$STATUS" != "Accepted" ]; then
    ID=$(/usr/libexec/PlistBuddy -c "Print id" "$OUT/notary.plist")
    xcrun notarytool log "$ID" --keychain-profile "$NOTARY_PROFILE" || true
    fail "Apple didn't accept the DMG ($STATUS); its log is above"
  fi
  xcrun stapler staple "$DMG" >/dev/null || fail "couldn't staple the DMG"
  spctl --assess --type open --context context:primary-signature "$DMG" || fail "Gatekeeper rejects the DMG"
  echo "DMG notarized and stapled"
else
  # The app inside is notarized and stapled, which is what Gatekeeper checks when Glyo opens.
  echo "DMG signed with Developer ID (no \"$NOTARY_PROFILE\" profile, so only the app inside is notarized)"
fi

step "Update feed"
GENERATE=$(find "$DERIVED/SourcePackages/artifacts" -path "*bin/generate_appcast" -type f | head -1)
[ -n "$GENERATE" ] || fail "Sparkle's generate_appcast wasn't found in $DERIVED"
FEED=$OUT/updates
mkdir -p "$FEED"
cp "$DMG" "$FEED/"
[ -f "docs/release-notes/$VERSION.md" ] && cp "docs/release-notes/$VERSION.md" "$FEED/Glyo-$VERSION.md"
[ -n "${APPCAST:-}" ] && cp "$APPCAST" "$FEED/appcast.xml"
# Signs the DMG with the private update key from your Keychain (Sparkle asks the Keychain; nobody sees the key).
"$GENERATE" --account glyo --download-url-prefix "https://github.com/$REPO/releases/download/v$VERSION/" \
  --embed-release-notes "$FEED" || fail "generate_appcast failed"
cp "$FEED/appcast.xml" "$OUT/appcast.xml"

step "Done"
echo "DMG:     $DMG"
echo "Appcast: $OUT/appcast.xml"
echo "Next: publish them by hand (docs/releasing.md, \"Publishing\")."

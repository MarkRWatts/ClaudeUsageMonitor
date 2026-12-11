#!/bin/zsh
# Archives Claude Usage Monitor (the macOS app), signs it with Developer ID, has Apple notarize it
# and staples the ticket on — a copy that opens on any Mac and never
# expires: the signature carries a secure timestamp, so it stays valid
# after the certificate itself runs out. To release one as an update to the
# copies already installed, run scripts/release-mac-update.sh, which calls
# this.
#
# It signs in to Apple with the App Store Connect API key rather than an
# Xcode account, so it runs the same from a terminal, a script or Claude;
# the key is for the notarization. Before the first run you need, once:
#   - a Developer ID Application certificate in the login keychain. Only the
#     Account Holder can make one: Xcode › Settings › Accounts › your team ›
#     Manage Certificates › + › Developer ID Application;
#   - the App Store Connect API key in ~/.appstoreconnect/private_keys;
#   - XcodeGen (brew install xcodegen).
# The app isn't sandboxed and needs no provisioning profile (its only
# entitlement is network.client): signing is manual, with the certificate alone.
#
# Copied from macOS-SMB-Mounter (MAC-APP-UPDATES-PATTERN.md). The key IDs can
# also be kept in scripts/release.env (gitignored; see release.env.example).
#
# Usage:
#   ASC_KEY_ID=<key id> ASC_ISSUER_ID=<issuer id> scripts/developer-id-mac.sh
#   DRY_RUN=1 scripts/developer-id-mac.sh      # archive only, no signing in
#
# The build number is the current time (yyyyMMddHHmm). The notarized app
# ends up zipped in build/developer-id/, named after its version and build;
# unzip it and drag Claude Usage Monitor into Applications.

set -euo pipefail

TEAM_ID=2Y2TMF4L4P

cd "${0:A:h}/.."
# ASC_KEY_ID / ASC_ISSUER_ID may come from scripts/release.env (gitignored).
[[ -z "${ASC_KEY_ID:-}" && -f scripts/release.env ]] && source scripts/release.env

if [[ -z "${DRY_RUN:-}" ]]; then
  : "${ASC_KEY_ID:?Set ASC_KEY_ID to the App Store Connect API key's ID}"
  : "${ASC_ISSUER_ID:?Set ASC_ISSUER_ID to the App Store Connect issuer ID}"
  KEY_PATH="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
  [[ -f "$KEY_PATH" ]] || { echo "No API key at $KEY_PATH" >&2; exit 1; }
  # Captured first: under pipefail, `security … | grep -q` can fail on a match
  # when grep exits early and security dies of SIGPIPE.
  IDENTITIES=$(security find-identity -v -p codesigning)
  grep -q "Developer ID Application: .*($TEAM_ID)" <<<"$IDENTITIES" \
    || { echo "No Developer ID Application certificate in the keychain (see the top of this script)" >&2; exit 1; }
fi

OUT_DIR="$PWD/build/developer-id"
BUILD_NUMBER=$(date +%Y%m%d%H%M)
WORK=$(mktemp -d)
# The archive and its dSYMs: gone on exit, unless a dry run is there to be
# looked at.
cleanup() { [[ -n "${DRY_RUN:-}" ]] || rm -rf "$WORK"; }
trap cleanup EXIT
ARCHIVE="$WORK/ClaudeUsageMonitor.xcarchive"

xcodegen generate --quiet

echo "Archiving build $BUILD_NUMBER…"
# A dry run may be on a Mac without the certificate: sign it ad hoc.
xcodebuild archive \
  -project ClaudeUsageMonitor.xcodeproj \
  -scheme ClaudeUsageMonitor \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -archivePath "$ARCHIVE" \
  -clonedSourcePackagesDirPath "$PWD/build/SourcePackages" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  ${DRY_RUN:+CODE_SIGN_IDENTITY=-} \
  | grep -E "error:|warning: .*(sign|provision)|ARCHIVE (SUCCEEDED|FAILED)" || true
[[ -d "$ARCHIVE" ]] || { echo "Archive failed" >&2; exit 1; }

if [[ -n "${DRY_RUN:-}" ]]; then
  echo "Archived at $ARCHIVE (DRY_RUN: not signed with Developer ID or notarized)."
  exit 0
fi

# Re-signed with Developer ID and written out as an app (destination
# "export") — the notarizing is done below, with notarytool, so the
# finished zip comes from a stapled app.
cat > "$WORK/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>destination</key><string>export</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
</dict>
</plist>
PLIST

echo "Signing with Developer ID…"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist "$WORK/ExportOptions.plist" \
  -exportPath "$WORK/export" \
  | grep -E "error:|EXPORT (SUCCEEDED|FAILED)" || true
APP="$WORK/export/ClaudeUsageMonitor.app"
[[ -d "$APP" ]] || { echo "Export failed" >&2; exit 1; }

# notarytool takes a zip, not a bare app; this one is only for the upload.
echo "Notarizing (usually a few minutes)…"
ditto -c -k --keepParent "$APP" "$WORK/notarize.zip"
xcrun notarytool submit "$WORK/notarize.zip" \
  --key "$KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" \
  --wait --output-format plist > "$WORK/notary.plist"
NOTARY_STATUS=$(/usr/libexec/PlistBuddy -c "Print :status" "$WORK/notary.plist")
NOTARY_ID=$(/usr/libexec/PlistBuddy -c "Print :id" "$WORK/notary.plist")
if [[ "$NOTARY_STATUS" != "Accepted" ]]; then
  echo "Notarization $NOTARY_STATUS. Apple's log:" >&2
  xcrun notarytool log "$NOTARY_ID" \
    --key "$KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" >&2
  exit 1
fi

# Stapled, so the app opens without Gatekeeper having to reach Apple first.
xcrun stapler staple -q "$APP"
spctl --assess --type execute "$APP" \
  || { echo "Gatekeeper rejected the notarized app" >&2; exit 1; }

# From the archive itself, so it can't disagree with what was built.
VERSION=$(/usr/libexec/PlistBuddy -c "Print :ApplicationProperties:CFBundleShortVersionString" "$ARCHIVE/Info.plist")
BUILD_NUMBER=$(/usr/libexec/PlistBuddy -c "Print :ApplicationProperties:CFBundleVersion" "$ARCHIVE/Info.plist")
mkdir -p "$OUT_DIR"
ZIP="$OUT_DIR/ClaudeUsageMonitor-$VERSION-$BUILD_NUMBER.zip"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "Notarized $VERSION ($BUILD_NUMBER): $ZIP"

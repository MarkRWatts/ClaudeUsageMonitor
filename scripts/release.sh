#!/bin/bash
# Builds a Developer ID–signed, notarised and stapled release of the macOS app, plus a
# Sparkle appcast for it.
#
#   scripts/release.sh [--notes notes.md] [--publish]
#
# Without --publish it stops after building and prints the `gh release create` command;
# with it, it creates the GitHub release v<CFBundleShortVersionString> and uploads the zip
# and appcast.xml. The app's SUFeedURL points at releases/latest/download/appcast.xml, so
# publishing is what makes the update visible to installed copies.
#
# Needs: a clean git tree, a "Developer ID Application" certificate, Sparkle's EdDSA private
# key in the login Keychain (generate_keys), and scripts/release.env (see release.env.example).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

REPO="MarkRWatts/ClaudeUsageMonitor"
SCHEME="ClaudeUsageMonitor"
APP_NAME="ClaudeUsageMonitor"
OUT="$ROOT/build/release"
PACKAGES="$ROOT/build/SourcePackages"

NOTES=""
PUBLISH=0
while [ $# -gt 0 ]; do
  case "$1" in
    --notes) NOTES="$2"; shift 2 ;;
    --publish) PUBLISH=1; shift ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

die() { echo "error: $*" >&2; exit 1; }
step() { echo; echo "==> $*"; }

# --- Preflight --------------------------------------------------------------------------

[ -f scripts/release.env ] || die "scripts/release.env is missing (copy release.env.example)"
# shellcheck disable=SC1091
source scripts/release.env
: "${ASC_KEY_ID:?ASC_KEY_ID not set in scripts/release.env}"
: "${ASC_ISSUER_ID:?ASC_ISSUER_ID not set in scripts/release.env}"
ASC_KEY_PATH="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
[ -f "$ASC_KEY_PATH" ] || die "App Store Connect key not found at $ASC_KEY_PATH"

if grep -q "REPLACE_WITH_SPARKLE_PUBLIC_ED_KEY" project.yml; then
  die "SUPublicEDKey in project.yml is still a placeholder — run Sparkle's generate_keys first"
fi

git diff --quiet HEAD -- || die "working tree has uncommitted changes; commit before releasing"
[ -z "$(git status --porcelain --untracked-files=normal)" ] \
  || die "working tree has untracked files; commit or remove them before releasing"

# Capture before matching: under pipefail, `cmd | grep -q` can fail when grep exits on the
# first match and the producer dies of SIGPIPE.
IDENTITIES=$(security find-identity -v -p codesigning)
grep -q "Developer ID Application" <<<"$IDENTITIES" \
  || die "no Developer ID Application certificate in the keychain"

if [ -n "$NOTES" ] && [ ! -f "$NOTES" ]; then die "notes file not found: $NOTES"; fi

AUTH_ARGS=(
  -allowProvisioningUpdates
  -authenticationKeyPath "$ASC_KEY_PATH"
  -authenticationKeyID "$ASC_KEY_ID"
  -authenticationKeyIssuerID "$ASC_ISSUER_ID"
)

rm -rf "$OUT"
mkdir -p "$OUT"

# --- Build ------------------------------------------------------------------------------

step "Generating Xcode project"
xcodegen generate --quiet

step "Archiving"
xcodebuild archive \
  -project "$APP_NAME.xcodeproj" \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination "generic/platform=macOS" \
  -archivePath "$OUT/$APP_NAME.xcarchive" \
  -clonedSourcePackagesDirPath "$PACKAGES" \
  "${AUTH_ARGS[@]}" \
  -quiet

step "Exporting with Developer ID"
xcodebuild -exportArchive \
  -archivePath "$OUT/$APP_NAME.xcarchive" \
  -exportOptionsPlist scripts/ExportOptions.plist \
  -exportPath "$OUT/export" \
  "${AUTH_ARGS[@]}" \
  -quiet

APP="$OUT/export/$APP_NAME.app"
[ -d "$APP" ] || die "export produced no $APP_NAME.app"

PLIST="$APP/Contents/Info.plist"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST")
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$PLIST")
TAG="v$VERSION"
echo "Version $VERSION (build $BUILD)"

if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  die "release $TAG already exists — bump CFBundleShortVersionString in project.yml"
fi

step "Verifying signature"
codesign --verify --deep --strict --verbose=2 "$APP"
SIGNATURE=$(codesign -dv --verbose=2 "$APP" 2>&1)
grep -q "Authority=Developer ID Application" <<<"$SIGNATURE" \
  || die "app is not signed with a Developer ID Application certificate"

# --- Notarise ---------------------------------------------------------------------------

step "Notarising (this usually takes a few minutes)"
SUBMIT_ZIP="$OUT/notarize-submit.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$SUBMIT_ZIP"
xcrun notarytool submit "$SUBMIT_ZIP" \
  --key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" \
  --wait --timeout 30m \
  --output-format json > "$OUT/notarize.json"
STATUS=$(/usr/bin/plutil -extract status raw "$OUT/notarize.json")
if [ "$STATUS" != "Accepted" ]; then
  SUBMISSION_ID=$(/usr/bin/plutil -extract id raw "$OUT/notarize.json")
  xcrun notarytool log "$SUBMISSION_ID" \
    --key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" || true
  die "notarisation status: $STATUS"
fi
rm -f "$SUBMIT_ZIP"

step "Stapling"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose=2 "$APP"

# --- Package and appcast ----------------------------------------------------------------

step "Packaging"
# The appcast directory only ever holds this release's archive, so the feed lists just the
# newest version — Sparkle needs nothing more, and older zips stay on their own releases.
APPCAST_DIR="$OUT/appcast"
mkdir -p "$APPCAST_DIR"
ZIP_NAME="$APP_NAME-$VERSION.zip"
ZIP="$APPCAST_DIR/$ZIP_NAME"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
if [ -n "$NOTES" ]; then
  # generate_appcast embeds release notes found next to the archive with the same name.
  cp "$NOTES" "$APPCAST_DIR/$APP_NAME-$VERSION.${NOTES##*.}"
fi

step "Generating appcast"
GENERATE_APPCAST="$PACKAGES/artifacts/sparkle/Sparkle/bin/generate_appcast"
[ -x "$GENERATE_APPCAST" ] || die "generate_appcast not found at $GENERATE_APPCAST"
"$GENERATE_APPCAST" \
  --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" \
  --embed-release-notes \
  "$APPCAST_DIR"
[ -f "$APPCAST_DIR/appcast.xml" ] || die "generate_appcast wrote no appcast.xml"
grep -q 'sparkle:edSignature' "$APPCAST_DIR/appcast.xml" \
  || die "appcast has no EdDSA signature — is the Sparkle private key in the Keychain?"

# --- Publish ----------------------------------------------------------------------------

NOTES_ARGS=(--generate-notes)
if [ -n "$NOTES" ]; then NOTES_ARGS=(--notes-file "$NOTES"); fi

PUBLISH_CMD=(gh release create "$TAG" "$ZIP" "$APPCAST_DIR/appcast.xml"
  --repo "$REPO" --title "$TAG" "${NOTES_ARGS[@]}")

echo
echo "Built $ZIP"
echo "      $APPCAST_DIR/appcast.xml"

if [ "$PUBLISH" -eq 1 ]; then
  step "Publishing $TAG"
  "${PUBLISH_CMD[@]}"
else
  echo
  echo "Not published. To publish (installed copies will then offer the update):"
  printf '  %q' "${PUBLISH_CMD[@]}"; echo
fi

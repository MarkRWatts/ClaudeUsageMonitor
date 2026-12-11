#!/bin/zsh
# Makes a Claude Usage Monitor update and publishes it at
# updates.markrwatts.com/claude-usage-monitor/, where every Developer ID copy
# of the app finds it (Sources/ClaudeUsageMonitor/Updates/MacUpdater.swift).
# Copied from macOS-SMB-Mounter (MAC-APP-UPDATES-PATTERN.md); this repo is on
# GitHub, so step 6 makes a GitHub release rather than a Forgejo one:
#
#   1. release notes are drafted from the pull requests merged since the
#      last release (its v* tag), and nothing goes further until you
#      approve them: publish as they are, edit them first, or cancel;
#   2. scripts/developer-id-mac.sh builds, signs and notarizes the app;
#   3. its zip and notes join the last few in build/mac-updates/, and
#      Sparkle's generate_appcast signs it with the update key from the
#      login Keychain and writes appcast.xml for them, the notes inside it
#      (the update window, and the app's What's New after it installs);
#   4. that folder is copied (rsync) to the VM whose Caddy serves
#      updates.markrwatts.com (ansible-homelab, host_vars/website-vm).
#      LAN-only for now; going live is a DNS and tunnel change, not an app one;
#   5. the commit built is tagged v<version>-<build> and the tag pushed,
#      which is where the next release's notes start;
#   6. a GitHub release is made for that tag (gh), with the notes and the
#      notarized zip attached, for installing a copy by hand.
#
# Before the first run you need, once:
#   - everything developer-id-mac.sh needs (see its top);
#   - the update key: the shared updates.markrwatts.com key (MediaVault's),
#     whose private half is the default key in the login Keychain and whose
#     public half is project.yml's SPARKLE_PUBLIC_ED_KEY. Nothing to make;
#   - a remote (origin, the GitHub repo) to push the tag to;
#   - the GitHub CLI, signed in (gh auth login).
#
# Usage:
#   ASC_KEY_ID=<key id> ASC_ISSUER_ID=<issuer id> scripts/release-mac-update.sh
#   scripts/release-mac-update.sh      # with the IDs in scripts/release.env
#   NO_UPLOAD=1 …      # stop after writing build/mac-updates/ (no tag or release)
#   NOTES_FILE=<file> NOTES_APPROVED=yes …
#                      # notes already read and approved: no questions, for
#                      # running it from a script or Claude
#
# The notes are Markdown-ish lines: "- " for a bullet, anything else a
# paragraph; **bold** and links aren't rendered, so keep them plain.
#
# A copy built before the updater (build.sh, or anything from before the
# first release) has no updater and must be replaced by hand once.

set -euo pipefail

cd "${0:A:h}/.."
# ASC_KEY_ID / ASC_ISSUER_ID may come from scripts/release.env (gitignored).
[[ -z "${ASC_KEY_ID:-}" && -f scripts/release.env ]] && source scripts/release.env
PACKAGES="$PWD/build/SourcePackages"
UPDATES="$PWD/build/mac-updates"
FEED_PREFIX="${FEED_PREFIX:-https://updates.markrwatts.com/claude-usage-monitor/}"
# By name, not address, so the site can move without a change here (APP-DEPLOY.md).
VM="${VM:-deploy@updates.markrwatts.com}"
VM_DIR="${VM_DIR:-www/updates.markrwatts.com/claude-usage-monitor/}"
VM_KEY="${VM_KEY:-$HOME/.ssh/dockerapps_deploy_ed25519}"
REPO="${REPO:-MarkRWatts/ClaudeUsageMonitor}"
# Older versions stay in the feed only as far back as this; the server's
# copy follows the folder (rsync --delete).
KEEP=3

# The notes and the tag describe HEAD, so HEAD has to be what's built.
git rev-parse -q --verify HEAD >/dev/null \
  || { echo "No commits yet: commit first, so the release is HEAD" >&2; exit 1; }
git diff --quiet HEAD && [[ -z "$(git ls-files --others --exclude-standard)" ]] \
  || { echo "Uncommitted changes: commit them first, so the release is HEAD" >&2; exit 1; }
if [[ -z "${NO_UPLOAD:-}" ]]; then
  git remote get-url origin >/dev/null 2>&1 \
    || { echo "No origin remote to push the release tag to (see the top of this script)" >&2; exit 1; }
  # Checked now, not after publishing: a release half made is worse than none.
  command -v gh >/dev/null && gh auth status >/dev/null 2>&1 \
    || { echo "gh isn't signed in to GitHub (see the top of this script)" >&2; exit 1; }
fi

grep -q 'SPARKLE_PUBLIC_ED_KEY: "[A-Za-z0-9+/=]\{40,\}"' project.yml \
  || { echo "No SPARKLE_PUBLIC_ED_KEY in project.yml (see the top of this script)" >&2; exit 1; }

# --- 1. Release notes, approved before anything is built ----------------

# What the app is built from; a pull request touching none of it (only the
# README, say) isn't in its notes.
# The iOS app and widget share this repo but aren't released here.
MAC_PATHS=(Sources/ClaudeUsageMonitor Sources/Shared Packages project.yml)
LAST_TAG=$(git describe --tags --abbrev=0 --match 'v*' HEAD 2>/dev/null || true)

draft_notes() {
  local range=${LAST_TAG:+$LAST_TAG..}HEAD merge subject title
  git log --merges --first-parent --format='%H' "$range" | while read -r merge; do
    git diff --quiet "$merge^1" "$merge" -- $MAC_PATHS && continue
    subject=$(git log -1 --format='%s' "$merge")
    # Forgejo's merge commits: "Merge pull request 'Title' (#N) from … into …".
    # GitHub's: "Merge pull request #N from …", with the title as the body.
    if [[ "$subject" =~ "^Merge pull request '(.*)' \(#[0-9]+\)" ]]; then
      title=$match[1]
    else
      title=$(git log -1 --format='%b' "$merge" | head -1)
    fi
    [[ -n "$title" ]] && echo "- $title"
  done
}

if [[ -n "${NOTES_FILE:-}" ]]; then
  [[ -f "$NOTES_FILE" ]] || { echo "No notes at $NOTES_FILE" >&2; exit 1; }
  NOTES=$(<"$NOTES_FILE")
else
  NOTES=$(draft_notes)
fi

if [[ "${NOTES_APPROVED:-}" != "yes" ]]; then
  [[ -t 0 ]] || { echo "Notes need approving: run this in a terminal, or pass NOTES_FILE=… NOTES_APPROVED=yes" >&2; exit 1; }
  DRAFT=$(mktemp -t claudeusagemonitor-notes).md
  print -r -- "$NOTES" > "$DRAFT"
  while true; do
    echo "\nRelease notes (pull requests since ${LAST_TAG:-the first commit} touching the app):\n"
    sed 's/^/    /' "$DRAFT"
    echo
    read -r "answer?Publish with these notes? [y]es / [e]dit / [n]o: "
    case "$answer" in
      y|Y|yes) break ;;
      e|E|edit) ${VISUAL:-${EDITOR:-vi}} "$DRAFT" ;;
      *) echo "Cancelled: nothing built or published."; rm -f "$DRAFT"; exit 1 ;;
    esac
  done
  NOTES=$(<"$DRAFT")
  rm -f "$DRAFT"
fi
[[ -n "${NOTES//[[:space:]]/}" ]] || { echo "The notes are empty: write at least a line" >&2; exit 1; }

# --- 2. Build -----------------------------------------------------------------

COMMIT=$(git rev-parse HEAD)
scripts/developer-id-mac.sh
ZIP=$(ls -t build/developer-id/ClaudeUsageMonitor-*.zip | head -1)
BASE=$(basename "$ZIP" .zip)

# --- 3. Appcast ---------------------------------------------------------------

mkdir -p "$UPDATES"
cp "$ZIP" "$UPDATES/"
# HTML with no DOCTYPE or body, which generate_appcast embeds in the item
# (it reads the file named like the zip): nothing more to serve, and the
# app has the notes in hand from the check itself.
print -r -- "$NOTES" | python3 -I -c '
import html, sys
lines = [l.rstrip() for l in sys.stdin.read().splitlines()]
out, in_list = [], False
for line in lines:
    bullet = line.startswith(("- ", "* "))
    if bullet and not in_list: out.append("<ul>"); in_list = True
    if not bullet and in_list: out.append("</ul>"); in_list = False
    if bullet: out.append("<li>" + html.escape(line[2:].strip()) + "</li>")
    elif line.strip(): out.append("<p>" + html.escape(line.strip()) + "</p>")
if in_list: out.append("</ul>")
print("\n".join(out))
' > "$UPDATES/$BASE.html"

old=( "$UPDATES"/ClaudeUsageMonitor-*.zip(Nom[$((KEEP + 1)),-1]) )
for f in $old; do rm -f -- "$f" "${f%.zip}.html"; done

# Signs each zip with the Keychain's private key and writes appcast.xml;
# no deltas, so the folder holds nothing but the zips and the feed.
"$PACKAGES/artifacts/sparkle/Sparkle/bin/generate_appcast" \
  --download-url-prefix "$FEED_PREFIX" \
  --maximum-deltas 0 \
  "$UPDATES"
echo "Appcast written: $UPDATES/appcast.xml"

if [[ -n "${NO_UPLOAD:-}" ]]; then
  echo "NO_UPLOAD: not copied to the server."
  exit 0
fi

# --- 4. Publish ---------------------------------------------------------------

rsync -av --delete -e "ssh -i $VM_KEY" \
  --include 'appcast.xml' --include 'ClaudeUsageMonitor-*.zip' --exclude '*' \
  --rsync-path "mkdir -p $VM_DIR && rsync" \
  "$UPDATES/" "$VM:$VM_DIR"

# --- 5. Tag: where the next release's notes start ---------------------------

TAG="v${BASE#ClaudeUsageMonitor-}"
git tag -a "$TAG" -m "Claude Usage Monitor ${BASE#ClaudeUsageMonitor-}" -m "$NOTES" "$COMMIT"
git push -q origin "refs/tags/$TAG"

# --- 6. GitHub release: the notes and the zip, on the tag -------------------

VERSION=${${BASE#ClaudeUsageMonitor-}%-*}
BUILD=${BASE##*-}
gh release create "$TAG" "$ZIP" \
  --repo "$REPO" \
  --title "Claude Usage Monitor $VERSION ($BUILD)" \
  --notes "$NOTES" \
  || { echo "The update is published and tagged, but the GitHub release failed. Make it with:" >&2
       echo "  gh release create $TAG $ZIP --repo $REPO --title \"Claude Usage Monitor $VERSION ($BUILD)\" --notes \"…\"" >&2
       exit 1; }

echo "Published $BASE, tagged $TAG, released on GitHub. Installed copies pick it up within a day, or at once from Settings › Check for Updates…"

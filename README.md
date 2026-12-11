# Claude Usage Monitor

A native macOS menu bar app, iOS app, and iOS widget that show your Claude account's usage
limits at a glance.

![Screenshot](screenshot.png)

**macOS**
- Menu bar icon: a hollow circle that fills white, clockwise from 12 o'clock, as your current
  5-hour session usage climbs from 0% to 100%. Settings lets you switch the display between
  the ring alone, ring + percentage, percentage alone, or percentage stacked over the 5-hour
  reset time (with or without the ring).
- Click the icon for a breakdown of your limits: the 5-hour session limit, the weekly
  all-model limit, the weekly Fable limit (when your plan meters Fable separately), and usage
  credits, with a sparkline of your recent session peaks under the 5-hour bar.
- A gear icon in that popover opens Settings: account details, current limits, the menu bar
  display style, a Launch at Login toggle, a Usage History window, Sign Out, and Quit.

**iOS**
- The app mirrors the same breakdown (5-hour session, weekly, weekly Fable, usage credits)
  with pull-to-refresh, a History screen, and a Settings screen for account details and Sign
  Out.
- A Home Screen widget (small/medium) and Lock Screen widgets (circular/inline/rectangular)
  show the same numbers without opening the app.

<p align="center">
  <img src="screenshot-ios.png" width="30%" alt="iOS app dashboard" />
  <img src="screenshot-ios-widgets.png" width="30%" alt="iOS Home Screen widgets" />
  <img src="screenshot-ios-lockscreen.png" width="30%" alt="iOS Lock Screen widgets" />
</p>

## How it works

There's no public Anthropic API for personal account usage stats. Both apps authenticate the
same way the claude.ai web app does (an embedded login window captures your session cookie,
stored in Keychain) and call the same internal endpoint claude.ai's own frontend uses:
`GET https://claude.ai/api/organizations/{organization_id}/usage`.

That endpoint is undocumented and unversioned — it could change or break without notice. This
is a personal utility built around it, not a supported integration.

The networking, models, credential storage, and login logic live in a local Swift Package,
`Packages/ClaudeUsageKit`, shared by all three targets (mac app, iOS app, widget extension) —
see [Project layout](#project-layout) below.

## Usage history

The usage endpoint reports only the current numbers — there's no history in it — so the apps
record their own. Every poll (the mac app's timer, the iOS app's foreground poll and background
refresh, and the widget's own timeline fetches) appends a sample and updates a per-window
aggregate under `~/Library/Application Support/ClaudeUsageMonitor/UsageHistory/` on macOS and the
App Group container on iOS, keyed by organization.

Windows are identified by their `resets_at` (truncated to whole seconds — the API reports
sub-second precision that the stored form drops, and an open window has to stay recognisable
across a save and reload). Utilization only climbs until a reset, so the peak across however
many samples got caught summarises a window well even when coverage was patchy. Full-resolution
samples are kept for a week; the window aggregates are kept indefinitely.

Plan changes reset every limit, which in the raw numbers is indistinguishable from a window
rolling over normally — except the new readings are measured against a different limit. So
history is segmented into *epochs*, detected on the organization's plan capabilities, and the
windows open at a change are flagged as truncated. Utilization is not comparable across an epoch
boundary; `spend`, being real currency, is.

Both apps chart it: peak-per-window bars for 5-hour sessions and weeks, and a 48-hour timeline
of raw samples. Charts are drawn one epoch at a time and averages are computed within an epoch,
so a plan change never averages two plans into one meaningless number. Bars that are still
running, were only partly recorded, or were cut short by a plan change are faded — their peaks
can't be read as final. macOS puts this in a Usage History window off Settings; iOS in a History
screen off the dashboard. Both offer Clear History.

## Building

Requires Xcode (full IDE, not just Command Line Tools) and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
brew install xcodegen
xcodegen generate
```

**macOS app:**

```bash
xcodebuild -project ClaudeUsageMonitor.xcodeproj -scheme ClaudeUsageMonitor -configuration Release build
```

The built `.app` will be under Xcode's DerivedData; copy it to `/Applications` for a stable,
permanent install (also avoids the ad-hoc code-signature changing — and Keychain re-prompting —
on every rebuild).

The macOS app requires macOS 13 Ventura or later.

**Releasing the macOS app:**

```bash
scripts/release-mac-update.sh
```

Installed copies update themselves with [Sparkle](https://sparkle-project.org) from one fixed feed,
`https://updates.markrwatts.com/claude-usage-monitor/appcast.xml`, and the newest copy is on the
download page at `https://updates.markrwatts.com/` (LAN only for now). A downloaded update installs
straight away and the app relaunches (a menu bar app rarely quits, so it doesn't wait for that), then
shows What's New. Settings has the Check for Updates… button and the two automatic toggles.
`Sources/ClaudeUsageMonitor/Updates/MacUpdater.swift` explains how. This follows
`MAC-APP-UPDATES-PATTERN.md` and `APP-DEPLOY.md`, copied from macOS-SMB-Mounter. The script works in
six steps:

1. **Notes, approved first.** It drafts release notes from the pull requests merged since the last
   `v*` tag that touched the macOS app, then waits for you: **y** publishes, **e** opens them in your
   editor, anything else cancels. Nothing is built before you approve. Unattended, pass
   `NOTES_FILE=<file> NOTES_APPROVED=yes` with notes already approved.
2. **Build.** `scripts/developer-id-mac.sh` builds the app with a `yyyyMMddHHmm` build number, signs
   it with Developer ID, has Apple notarize it and staples the ticket.
3. **Appcast.** The new zip and its notes join the last three releases in `build/mac-updates/`.
   Sparkle's `generate_appcast` signs them with the update key and writes `appcast.xml`, with the
   notes inside it.
4. **Publish.** The folder is copied with rsync to `deploy@updates.markrwatts.com` (website-vm). The
   download page picks it up within two minutes.
5. **Tag.** The commit that was built is tagged `v<version>-<build>`, and the tag is pushed. The next
   release's notes start there.
6. **GitHub release.** A release is made for that tag, with the notes and the notarized zip attached.

Once, before the first release:

- A Developer ID Application certificate in the login Keychain.
- The App Store Connect API key in `~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8`. Pass
  `ASC_KEY_ID` and `ASC_ISSUER_ID` in the environment, or put them in `scripts/release.env`, copied
  from `scripts/release.env.example`. That file is gitignored.
- `~/.ssh/dockerapps_deploy_ed25519` for the upload, and `gh` signed in.

The working copy has to be clean, because the notes and the tag describe `HEAD`. Release notes come
from the pull requests' merge commits, so merge pull requests with merge commits, not squash.
`NO_UPLOAD=1` stops after step 3, with no tag or release. To release a new version, bump
`MARKETING_VERSION` in `project.yml`. The build number is the release time, so it never needs editing.

The update key is the shared updates.markrwatts.com key: its public half is `SPARKLE_PUBLIC_ED_KEY` in
`project.yml`, and its private half is the default Sparkle key in the login Keychain of the Mac that
makes releases. Without that key, installed copies will never accept another update.

A copy from before the first release (2.1 or earlier, or a local build) has no working updater: install
the first release by hand. After that, each release arrives on its own. Debug builds don't update
themselves.

**iOS app + widget:**

Open `ClaudeUsageMonitor.xcodeproj` in Xcode, select the `ClaudeUsageMonitorIOS` scheme, and
run on a Simulator or device. The iOS app and widget extension share an App Group
(`group.com.markwatts.ClaudeUsageMonitor`) so the widget can read the credential the app saves
— this needs a signing team on both the `ClaudeUsageMonitorIOS` and `ClaudeUsageWidget` targets
(a free personal team is enough; App Groups work fine on Simulator without a paid account).
`project.yml`'s `DEVELOPMENT_TEAM` is set to the maintainer's team ID (`2Y2TMF4L4P`); if you're
building this on your own Apple ID, change it there (or override it per-target in Xcode's
Signing & Capabilities) before running `xcodegen generate`.

To add the widget: long-press the Home Screen, tap the `+` in the top corner, and search for
"Claude Usage". Lock Screen widgets are added from the Lock Screen customization UI.

## Project layout

- `Packages/ClaudeUsageKit/` — shared Swift Package: usage API client and response models,
  Keychain-backed credential storage (with optional App Group access group for cross-process
  sharing), the login cookie → credential logic, the `UsageStore` observable state, formatting
  helpers, the widget's App-Group-backed usage snapshot cache, and the usage history recorder
  (see [Usage history](#usage-history)).
- `Sources/ClaudeUsageMonitor/` — macOS app: login window (`WKWebView`), the custom-drawn ring
  icon and `NSStatusItem` controller, and SwiftUI views for the popover and settings window.
- `Sources/ClaudeUsageMonitorIOS/` — iOS app: login sheet (`WKWebView`), the usage dashboard
  and settings screens, and `BGAppRefreshTask` scheduling.
- `Sources/ClaudeUsageWidget/` — the WidgetKit extension: `TimelineProvider` and the Home
  Screen / Lock Screen widget views.
- `Sources/Shared/` — SwiftUI compiled into both app targets: the history charts (Swift Charts
  bar, timeline and sparkline views) and the loader behind them. Small views like `UsageBarRow`
  stay duplicated per platform, where each app styles them to its own conventions; the charts
  are identical on both and too big to keep in two places.

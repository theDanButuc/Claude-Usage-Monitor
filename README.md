# ClaudeUsageMonitor · v2.4.3

A native macOS menu-bar app that tracks your [Claude.ai](https://claude.ai) usage in real time — no API key needed.

<img src="ClaudeUsageMonitor/Assets/AppIcon_128.png" width="128" alt="App Icon" />

---

## Changelog

### v2.4.3
- **Choose your organization** — if your account belongs to more than one organization (e.g. personal + Team), right-click the menu bar icon and use the **Organization** submenu to choose whose usage is shown. If that organization's usage can't be loaded, the app shows another one and says so; contributed by [nrandersen](https://github.com/nrandersen) ([#13](https://github.com/theDanButuc/Claude-Usage-Monitor/pull/13)), with a follow-up fix in [#39](https://github.com/theDanButuc/Claude-Usage-Monitor/pull/39)

### v2.4.2
- **Launch at Login** — right-click the menu bar icon and choose **Launch at Login** to start the app when you log in to your Mac; off by default

### v2.4.1
- **No unencrypted copies of the session key** — v2.4.0 moved the key to the Keychain but left copies in the app's cache and in the login window's cookies; this version deletes them, and does so again after every sign-in
- **Version in the popover** — the footer shows which version you are running

### v2.4.0
- **Signed and notarized by Apple** — macOS no longer blocks the app the first time you open it ([#33](https://github.com/theDanButuc/Claude-Usage-Monitor/issues/33))
- **Session key in the Keychain** — the key that keeps you signed in is now stored encrypted in the macOS Keychain; it is moved there at the first launch and the unencrypted copies are deleted ([#22](https://github.com/theDanButuc/Claude-Usage-Monitor/issues/22)). If you go back to an older version, you need to log in again

### v2.3.4
- **Updates install properly** — "Quit & Install" quits the app so Finder can replace it, and the new version starts by itself; before, the update could fail and be offered again until a restart ([#27](https://github.com/theDanButuc/Claude-Usage-Monitor/issues/27)). To update to this version, quit the app first, then drag the new one to Applications
- **Warning for old data** — the menu bar shows ⚠ before the percentages when the data is older than 10 minutes ([#23](https://github.com/theDanButuc/Claude-Usage-Monitor/issues/23))
- **No more warnings or notifications** — the app no longer shows usage warnings in the popover or sends system notifications; it only shows your usage ([#28](https://github.com/theDanButuc/Claude-Usage-Monitor/issues/28))
- **Documentation** — the security policy and the README now match how the app works, with new screenshots ([#21](https://github.com/theDanButuc/Claude-Usage-Monitor/issues/21), [#19](https://github.com/theDanButuc/Claude-Usage-Monitor/issues/19))

### v2.3.3
- **Login window loop fixed** — the login window no longer closes and reopens over and over when the session has expired or Claude.ai refuses access to usage data, and it stays closed after you close it; click the menu bar icon to open it again ([#4](https://github.com/theDanButuc/Claude-Usage-Monitor/issues/4))
- **Sign-in detection** — the login window now also notices when Claude.ai finishes signing in without a full page load, contributed by [weichenyeh](https://github.com/weichenyeh) ([#7](https://github.com/theDanButuc/Claude-Usage-Monitor/pull/7))
- **Popover layout** — the popover now fits its content, without empty strips above the header and below the footer; the refresh button no longer spins ([#8](https://github.com/theDanButuc/Claude-Usage-Monitor/issues/8))
- **No more usage tips** — the tips above the usage bars are gone; only the warning at 95% of the session limit remains ([#16](https://github.com/theDanButuc/Claude-Usage-Monitor/issues/16))

### v2.3.2
- **Google sign-in fixed** — "Continue with Google" and other sign-in popups now open in the login window instead of doing nothing; links such as "Contact support" open in your browser ([#5](https://github.com/theDanButuc/Claude-Usage-Monitor/issues/5))
- **Correct organization** — accounts with more than one organization (e.g. personal + Team) now get the one with claude.ai usage instead of the first in the list; signing in again re-picks it ([#6](https://github.com/theDanButuc/Claude-Usage-Monitor/issues/6))
- **Visible errors** — rate limits (HTTP 429) and server errors are shown in a banner instead of an empty panel, and the last good numbers stay on screen
- **0% bars** — the 5-hour and weekly bars now show 0% at the start of a window instead of "No data"
- **Diagnostic logs** — status codes and organization choice are logged (never your session key); see them with `log stream --predicate 'subsystem == "ClaudeUsageMonitor"' --info`

### v2.2.1
- **Hourly update check** — app now checks for new versions every hour in the background, not just at launch
- **In-app download** — when an update is available, click "Update Now" to download the DMG directly in the app; a progress bar is shown during download; click "Open & Install" when ready — Finder opens the DMG for a 1-step drag-install

### v2.2.0
- **Claude Design usage bar** — new weekly progress bar for Claude Design usage, shown automatically when your plan has Claude Design allocation; tracks the `seven_day_omelette` bucket from the API

### v2.1.0
- **Daily routine runs** — new progress bar tracking Claude Code Routine run budget per day (Pro: 5/day, Max: 15/day, Team/Enterprise: 25/day); shown automatically when your plan includes Routines
- **Routine run notifications** — alerts when 1 run remains and when all runs are exhausted for the day
- Data fetched from a dedicated API endpoint (`/v1/code/routines/run-budget`), plan limits are read directly from the API — no hardcoding

### v2.0.0
- **Direct API** — migrated from DOM scraping + JS injection (WKWebView) to direct URLSession calls against Claude's internal REST API; faster, more reliable, no page-load delays
- **Sonnet usage bar** — dedicated weekly progress bar for Sonnet model usage (Max plan only), contributed by [DukeOfCheese](https://github.com/DukeOfCheese)
- **Extra usage bar** — monthly credit spend progress when Extra Usage is enabled on your account, contributed by [DukeOfCheese](https://github.com/DukeOfCheese)
- **Cleaner auth flow** — session key extracted once from login WKWebView; all subsequent requests are plain URLSession with no browser overhead

---

## Demo

<img src="screenshots/recording.gif" alt="ClaudeUsageMonitor demo" />

<img src="screenshots/Screenshot.png" width="260" alt="ClaudeUsageMonitor popover" />
<img src="screenshots/Extra Usage.png" width="260" alt="ClaudeUsageMonitor - extra usage bar" />

---

## Features

- **Menu-bar only** — no Dock icon, stays out of your way
- **Usage in the menu bar** — session and weekly percentages next to the icon (`78% | 62%`)
- **Colour-coded bars** — the bars in the popover turn orange at 50% and red at 80%
- **Multi-bar dashboard** — separate horizontal bars for Current session, Weekly limits (all models), Sonnet-specific usage (Max plan), and Claude Design usage
- **Daily routine runs** — tracks Claude Code Routine run budget per day (Pro: 5, Max: 15, Team/Enterprise: 25), shown automatically when your plan includes Routines
- **Extra usage tracking** — displays monthly credit spend progress when Extra Usage is enabled on your account
- **Direct API** — reads data straight from Claude's internal API; no DOM scraping, no JS injection
- **Reset countdowns** — "Resets in X hr Y min" for the session window; "Resets [Day] [Time]" for weekly limits
- **Configurable auto-refresh** — 30s / 1m / 2m / 5m / 10m, set via right-click menu
- **Stale data warning** — the menu bar shows ⚠ before the percentages when the data is older than 10 minutes; the popover and the right-click menu say so too
- **Launch at Login** — optional, set via right-click menu
- **Right-click context menu** — quick usage info and settings without opening the popover
- **In-app update banner** — shown when a new version is available on GitHub; checks every hour automatically
- **One-click update download** — "Update Now" downloads the DMG in-app with a progress bar; "Quit & Install" opens it in Finder and quits the app; drag it to Applications and the new version starts by itself
- **Persisted login** — you only log in once; session is reused automatically

---

## Installation (recommended — pre-built DMG)

> **Requires macOS 13 Ventura or later.**

### Step 1 — Download

Download the latest **ClaudeUsageMonitor.dmg** from the [Releases page](https://github.com/theDanButuc/Claude-Usage-Monitor/releases/latest).

### Step 2 — Install

1. Double-click `ClaudeUsageMonitor.dmg` to mount it
2. Drag **ClaudeUsageMonitor** into the **Applications** folder shortcut

### Step 3 — First launch

Open **ClaudeUsageMonitor** from Applications. The app is signed and notarized by Apple. macOS may ask once if you want to open an app downloaded from the internet: click **Open**.

### Step 4 — Log in to Claude

A browser window opens automatically on first run. Log in to your Claude.ai account normally. The window closes by itself when login succeeds, and your usage appears next to the icon in the menu bar.

### Homebrew (alternative)

```bash
brew tap theDanButuc/tap
brew install --cask claude-usage-monitor
```

---

## Usage

The menu bar shows two percentages next to the icon:

| Menu bar | Meaning |
|----------|---------|
| `78% \| 62%` | **Current session** 78% used, **weekly limit** (all models) 62% used |
| `78%` or `62%` | Only the session or only the weekly limit has data |
| `⚠ 78% \| 62%` | The data is older than 10 minutes |
| Icon only | No data yet |

**Left-click** the icon to open the popover:

- **Plan usage limits** section with progress bars:
  - **Current session** — rate-limit window usage with "Resets in X hr Y min" countdown
  - **Weekly limits / All models** — billing-period usage with reset day and time (e.g. "Resets Fri 10:00 AM")
  - **Sonnet** — Sonnet-specific weekly usage (Max plan only), shown once usage is above 0%
  - **Claude Design** — weekly Claude Design usage bar, shown once usage is above 0%
  - **Extra usage** — monthly credit spend bar (X of Y credits), shown only when Extra Usage is enabled on your account
  - **Daily routine runs** — run budget bar for Claude Code Routines (shown when your plan includes Routines)
- **Refresh button** (↻) — force an immediate refresh
- **Quit button** — exit the app

**Right-click** the icon for a quick context menu:

- Current usage and reset countdown at a glance
- **Organization** submenu — choose whose usage is shown, if your account belongs to more than one organization (persisted across launches)
- **Refresh Interval** submenu — choose 30s / 1m / 2m / 5m / 10m (persisted across launches)
- **Launch at Login** — start the app when you log in to your Mac (off by default)
- **Refresh Now** — immediate refresh
- **Quit**

---

## Building from source

You need **Xcode Command Line Tools** (free) — full Xcode is not required.

```bash
xcode-select --install   # if not already installed
```

Clone and build:

```bash
git clone https://github.com/theDanButuc/Claude-Usage-Monitor.git
cd Claude-Usage-Monitor

bash scripts/build.sh             # native arch (arm64 or x86_64)
bash scripts/build.sh --universal # universal binary (arm64 + x86_64)
```

Produces `dist/ClaudeUsageMonitor-vX.Y.Z-dev+<commit>.dmg`.

Local builds get a `-dev` version (latest release tag + commit) and never show the update banner, so they can't be mistaken for a release. Official releases are built by GitHub Actions from the pushed `vX.Y.Z` tag; to use the app day to day, install the DMG from [Releases](https://github.com/theDanButuc/Claude-Usage-Monitor/releases/latest).

### Regenerate the app icon

```bash
swift scripts/make_icon.swift
# Produces /tmp/AppIcon.icns — copy to ClaudeUsageMonitor/Assets/AppIcon.icns
```


---

## How it works

### Data source

The app calls Claude's internal REST API directly:

- `GET /api/organizations` — resolves your organisation ID (cached after first call)
- `GET /api/organizations/{org_id}/usage` — returns utilization percentages and reset timestamps for all windows (`five_hour`, `seven_day`, `seven_day_sonnet`, `seven_day_omelette`, `extra_usage`)
- `GET /v1/code/routines/run-budget` — returns daily routine run budget (`used` / `limit`); called automatically after each usage refresh

Auth is via the `sessionKey` cookie, extracted from the login WKWebView after OAuth and stored in the Keychain, or in `UserDefaults` if the app is ad-hoc signed (see [SECURITY.md](SECURITY.md)). All subsequent requests are plain `URLSession` calls — no WKWebView or JS injection at runtime.

### Session persistence

On first launch a browser window opens so you can log in to Claude.ai. The `sessionKey` cookie is extracted and stored locally. If the session expires, the login window reappears automatically.

---

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| macOS says it can't verify the app or its developer | You have v2.3.4 or older, which isn't notarized. Install the [latest version](https://github.com/theDanButuc/Claude-Usage-Monitor/releases/latest) |
| Login window appears again | Your Claude session expired — log in again. If you closed the window, click the menu bar icon to reopen it |
| All bars show 0% | Normal at the start of a new session or weekly window. If claude.ai shows a different value, use **Refresh Now** |
| Sonnet bar not visible | Only shown on Max plan accounts, once usage is above 0% |
| Extra usage bar not visible | Only shown when Extra Usage is enabled on your Claude account |
| Routine runs bar not visible | Only shown when your plan includes Claude Code Routines (Pro, Max, Team, Enterprise) |
| Claude Design bar not visible | Only shown when your plan includes a Claude Design allocation and usage is above 0% |
| Icon missing from menu bar | Quit via the popover's Quit button and re-open the app |
| App won't launch after macOS update | Rebuild from source with the updated SDK |

---

## Project structure

```
ClaudeUsageMonitor/
├── ClaudeUsageMonitor/
│   ├── ClaudeUsageMonitorApp.swift   # @main entry point
│   ├── AppDelegate.swift             # Status bar, popover, refresh timer
│   ├── LoginWindowController.swift   # Login window (WebView)
│   ├── Models/
│   │   └── UsageData.swift           # Data model + computed helpers
│   ├── Services/
│   │   ├── ClaudeAPIService.swift    # URLSession-based API client (replaces WebScrapingService)
│   │   ├── SessionKeyStore.swift     # Session key storage (Keychain)
│   │   ├── WebScrapingService.swift  # Empty, kept for the Xcode project
│   │   └── UpdateService.swift       # GitHub Releases update check
│   ├── Views/
│   │   ├── ContentView.swift         # Popover UI
│   │   └── CircularProgressView.swift
│   ├── Assets/                       # App icon and menu bar icon
│   ├── Info.plist
│   └── ClaudeUsageMonitor.entitlements
├── scripts/
│   ├── build.sh                       # Local build + DMG script
│   └── make_icon.swift               # Icon generator (Swift script)
├── screenshots/                      # Images used in this README
├── .github/workflows/
│   ├── release.yml                   # CI: build, sign, notarize & publish DMG on git tag
│   └── update-homebrew-tap.yml       # CI: update Homebrew cask after release
├── ClaudeUsageMonitor.xcodeproj/      # Xcode project
└── .gitignore
```

---

## Requirements

- macOS 13 Ventura or later
- An active Claude.ai account (Free, Pro, Team, or Max)
- Internet connection

---

## License

MIT License. Feel free to use Claude Usage Monitor and contribute.

---

## Acknowledgements

| | |
|---|---|
| [![DukeOfCheese](https://github.com/DukeOfCheese.png?size=50)](https://github.com/DukeOfCheese) | **[DukeOfCheese](https://github.com/DukeOfCheese)** — proposed the migration from DOM scraping to direct API calls, the Sonnet usage bar, and the extra usage bar ([PR #3](https://github.com/theDanButuc/Claude-Usage-Monitor/pull/3)). These ideas shaped v2.0.0. |

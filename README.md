# 📊 iVidiSystemMonitor

> A closer look at your Mac. Live system insights, beautifully at hand.

[![Report Bug](https://img.shields.io/badge/Report-Bug-red)](https://github.com/VidiPT89/iVidiSystemMonitor/issues)
[![Request Feature](https://img.shields.io/badge/Request-Feature-blue)](https://github.com/VidiPT89/iVidiSystemMonitor/issues)
[![macOS](https://img.shields.io/badge/macOS-14%2B-black)](https://github.com/VidiPT89/iVidiSystemMonitor)

<p align="center"><img src="Resources/AppIcon.png" width="144" alt="iVidiSystemMonitor CPU, memory, disk and network logo"></p>

## ✨ Features

- ✅ Separate menu bar items for CPU, GPU, memory, disk, network and battery, each opening its own detail panel
- ✅ Native dashboard with five-minute charts and dedicated resource views
- ✅ Total and per-core CPU utilization, plus GPU utilization and graphics memory
- ✅ Per-app CPU and memory (helper processes included) with a five-minute history for each app
- ✅ Memory breakdown: apps, wired, compressed, cache, free and swap
- ✅ Quick clean: releases the memory cache in seconds, with a live result of the memory freed
- ✅ Deep clean: flushes pending writes, releases the cache and ranks the apps using the most RAM (helpers included) so you can quit the ones you choose
- ✅ Quick clean from the menu bar, the Dock menu, `⇧⌘K` or the global shortcut `⌃⌥⌘K`; deep clean with `⌥⇧⌘K`
- ✅ Optional password-free cleanup: one authorization adds a sudoers rule limited to `/usr/sbin/purge`, removable in Settings
- ✅ Seven days of history, kept on your Mac, with the apps behind the busy moments
- ✅ Memory pressure, disk read and write speeds, and background processes
- ✅ Mounted volumes with used and available storage, and one-click eject for external drives
- ✅ Large file finder for your home folder, with Show in Finder and Move to Trash
- ✅ Download and upload rates, local IP, gateway and on-demand public IP
- ✅ Battery charge, health, charge cycles, capacity and temperature, thermal state and uptime
- ✅ Notifications when CPU, memory, disk, battery or temperature cross your limits, with a quick clean action
- ✅ CSV export of the metric history and per-app usage
- ✅ Optional read-only web dashboard and REST API (`/api/metrics`, `/api/apps`), protected by a passkey, local-only by default with an IP allow list for the local network
- ✅ English by default, with Portuguese (Portugal) in Settings; numbers follow the chosen language
- ✅ Open at login and optional menu-bar-only mode without a Dock icon
- ✅ Dark, light and system appearance
- ✅ Animated cleanup ring, sliding navigation, staggered cards, numeric transitions and reduced motion support
- ✅ Configurable refresh interval and pause/resume controls
- ✅ Light on resources: about 2% of one core, with or without the window open
- ✅ Entirely local, with no accounts, analytics or third-party dependencies

## 🛠️ Tech Stack

| Category | Technology |
|----------|------------|
| Language | Swift 5.9 |
| Interface | SwiftUI, AppKit, Swift Charts |
| System metrics | Mach, sysctl, getifaddrs, IOKit |
| Preferences | UserDefaults |
| Build | Swift Package Manager |
| Tests | XCTest, GitHub Actions |
| Platform | macOS 14 or later |

## 🚀 Quick Start

### Prerequisites

- macOS 14 or later
- Xcode 15 or later, with command line tools selected

### Mac App Store

A sandboxed build has been submitted to the Mac App Store as **iVidiSystemMonitor** (December 2026). In that build memory cleanup works without a password: the app briefly reserves memory so macOS releases cache and compresses idle memory. Deep clean lists the apps using the most memory and brings the one you pick to the front, so you can quit it. The large file finder searches a folder you choose. The App Store project lives in `AppStore/` (`xcodegen --spec AppStore/project.yml`).

### Installation

```bash
git clone https://github.com/VidiPT89/iVidiSystemMonitor.git
cd iVidiSystemMonitor
scripts/install.sh
```

`scripts/install.sh` builds the app, installs it in `/Applications` (replacing an older copy) and opens it. To build without installing, run `scripts/build-app.sh` and open `build/iVidiSystemMonitor.app`. The app uses an ad hoc local signature; distribution outside your own Mac requires Developer ID signing and notarization, which this repository does not include.

For development, open `Package.swift` in Xcode or use `swift run`.

## 📖 Usage

1. The app starts in English; switch to Portuguese (Portugal) in **Settings**, together with appearance, menu bar items, refresh interval, alerts and web access.
2. Each menu bar item (CPU, GPU, memory, disk, network, battery) opens its own panel. Turn items on or off in Settings, or ⌘-drag them to reorder.
3. The dashboard has Overview, Processor, Memory, Storage, Network, Power, Apps and History sections. Closing it keeps the menu bar items running.
4. **Open at login** and **Show icon in the Dock** are in Settings → Startup and Dock. When macOS opens the app at login it stays in the menu bar, without a window.
5. `⌘1` to `⌘8` jump to each section and `⌘,` opens Settings.
6. Use **Live** to pause or resume sampling. The live charts cover the last five minutes.

### History

**History** shows processor, memory and network over the last hour, 24 hours or 7 days, and which apps were behind the busy moments. The app saves one average per minute, with the name of the busiest app, in `~/Library/Application Support/dev.ividi.iSystemMonitor/history.jsonl` (about 1 MB for seven days). It never leaves your Mac. Turn it off or delete it in **Settings → History**.

### Memory cleanup

- **Quick clean** runs macOS's `/usr/sbin/purge` to release the file cache. Available from the dashboard, every menu bar memory panel, the Dock menu, `⇧⌘K` and the global shortcut `⌃⌥⌘K`.
- **Deep clean** (`⌥⇧⌘K`) writes pending data to disk, releases the cache and then lists the apps using the most memory (helper processes included). Quitting the apps you select is the only way to free the RAM they hold; each app may ask to save open work. Nothing is quit without your choice.
- The first cleanup asks for your administrator password once and adds a sudoers rule that lets your account run only `/usr/sbin/purge` without a password. Turn **Clean without asking for a password** off in Settings to remove the rule.

macOS already manages RAM automatically. Purging does not release memory owned by running apps and does not guarantee a speed improvement; a cold cache can briefly slow file access. Only the App Store build briefly reserves memory, as described above; neither build cleans automatically.

### Alerts, export and web access

- **Alerts** (off by default) notify you when the CPU stays above your limit for 30 seconds, when macOS reports memory pressure for 30 seconds, when the disk is almost full, the battery is low or the Mac runs hot. CPU and memory alerts name the app using the most. Each alert repeats at most every 15 minutes, and disk and battery alerts repeat only if things get worse. The memory alert has a Quick clean button.
- **Export** the five-minute history or per-app usage as CSV from Settings or the Apps section.
- **Web access** (off by default) serves a read-only dashboard and a JSON API on port 8089. Every API request needs the `X-API-Key` header with the passkey shown in Settings:

```bash
curl -H "X-API-Key: <passkey>" http://localhost:8089/api/metrics
curl -H "X-API-Key: <passkey>" http://localhost:8089/api/apps
```

It listens on this Mac only unless you allow the local network, where you can restrict it to specific IP addresses. The connection is plain HTTP, so use it only on networks you trust.

### Reading the metrics

CPU percentages come from differences between samples; per-app CPU uses 100% for one full core. Memory follows Activity Monitor's accounting (apps + wired + compressed); cache is file-backed memory macOS can reclaim at any time. Memory pressure is the level macOS itself uses; a high percentage with normal pressure is fine. Disk sizes use decimal units and count reclaimable space as free, like Finder. Background processes are limited to your account: macOS does not let apps read system-owned ones such as Spotlight. GPU utilization comes from the graphics driver's statistics. Network rates measure observed traffic, including local traffic, not your broadband speed; the public IP is only requested when you press **Show** (api.ipify.org). APFS volumes can share free space. Battery health compares the current full-charge capacity with the design capacity. The large file finder searches your home folder, skips `Library`, and deleting moves files to the Trash.

## 🧪 Testing

```bash
swift test
scripts/build-app.sh
```

Tests cover CPU accounting, counter wrap, network counter resets, live metric bounds, per-app sampling and helper attribution, battery and route parsing, alert rules, history storage and averages, CSV escaping, locale-aware formatting, the sudoers rule script (run unprivileged against a temporary file) and the web server end to end (401 without the passkey, 200 with it, busy and invalid ports). The administrator-authorized cleanup itself is intentionally not invoked by automated tests.

## 📄 License

Distributed under the MIT License. See [LICENSE](LICENSE) for details. The license is repository documentation and is not included in the app interface or bundle.

## 👨‍💻 Author

**David Arsénio Martins**

- 🌐 Website: [ividi.dev](https://ividi.dev/)
- 🐙 GitHub: [@VidiPT89](https://github.com/VidiPT89/)

## 🤝 Contributing

Issues and feature requests are welcome on the [issues page](https://github.com/VidiPT89/iVidiSystemMonitor/issues).

---

<p align="center">Developed by <a href="https://ividi.dev/">David Arsénio Martins</a></p>
<p align="center">⭐ If you like this project, give it a star!</p>

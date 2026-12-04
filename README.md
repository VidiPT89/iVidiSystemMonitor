# 📊 iSystemMonitor

> A closer look at your Mac. Live system insights, beautifully at hand.

[![Report Bug](https://img.shields.io/badge/Report-Bug-red)](https://github.com/VidiPT89/iSystemMonitor/issues)
[![Request Feature](https://img.shields.io/badge/Request-Feature-blue)](https://github.com/VidiPT89/iSystemMonitor/issues)
[![macOS](https://img.shields.io/badge/macOS-14%2B-black)](https://github.com/VidiPT89/iSystemMonitor)

<p align="center"><img src="Resources/AppIcon.png" width="144" alt="iSystemMonitor CPU, memory, disk and network logo"></p>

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
- ✅ Mounted volumes with used and available storage, and one-click eject for external drives
- ✅ Large file finder for your home folder, with Show in Finder and Move to Trash
- ✅ Download and upload rates, local IP, gateway and on-demand public IP
- ✅ Battery charge, health, charge cycles, capacity and temperature, thermal state and uptime
- ✅ Notifications when CPU, memory, disk, battery or temperature cross your limits, with a quick clean action
- ✅ CSV export of the metric history and per-app usage
- ✅ Optional read-only web dashboard and REST API (`/api/metrics`, `/api/apps`), protected by a passkey, local-only by default with an IP allow list for the local network
- ✅ Portuguese (Portugal) and English, switchable in Settings
- ✅ Dark, light and system appearance
- ✅ Animated cleanup ring, sliding navigation, staggered cards, numeric transitions and reduced motion support
- ✅ Configurable refresh interval and pause/resume controls
- ✅ Light on resources: about 1–2% CPU with only the menu bar items running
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

### Installation

```bash
git clone https://github.com/VidiPT89/iSystemMonitor.git
cd iSystemMonitor
scripts/build-app.sh
open build/iSystemMonitor.app
```

Drag the built app to Applications if desired. The script builds for the current Mac's architecture and applies an ad hoc local signature. Distribution outside your own Mac requires Developer ID signing and notarization; this repository does not include a notarized installer.

For development, open `Package.swift` in Xcode or use `swift run`.

## 📖 Usage

1. Open the app to see the dashboard and menu bar indicators.
2. Select a resource in the sidebar for details, or click the menu bar item for a compact summary.
3. Open **Settings** to choose language, appearance, visible indicators and a 1, 2 or 5 second refresh interval.
4. Use **Live** to pause or resume sampling. History is kept in memory for up to five minutes and is not saved to disk.
5. In **Memory**, choose **Clean memory** for an optional file-cache purge. Confirm the explanation and authorize through the macOS prompt. Cancelling leaves the operation unperformed.

### Memory cleanup

macOS already manages RAM automatically. The cleanup command uses the system's `/usr/sbin/purge` utility to flush file caches. It does **not** release memory still owned by running applications, close processes or guarantee a speed improvement. A cold cache can temporarily slow file access. The app never allocates large amounts of memory to force pressure, and does not run cleanup automatically. No administrator password is collected or stored by the app.

### Reading the metrics

CPU percentages are calculated from differences between samples; the first reading needs a second sample. RAM is an estimate based on Mach virtual-memory statistics and may differ slightly from Activity Monitor. Network rates measure observed traffic, including local traffic, rather than your broadband connection's maximum speed. Physical `en*` interfaces are counted to avoid counting VPN tunnels twice. Storage refreshes every 30 seconds; APFS volumes can share free space. Thermal state is supplied by macOS, not a temperature measurement. Battery details appear only when supplied by the hardware.

## 🧪 Testing

```bash
swift test
scripts/build-app.sh
```

Tests cover CPU accounting, counter wrap, missing samples, network counter resets and live metric bounds. The administrator-authorized cleanup is intentionally not invoked by automated tests.

## 📄 License

Distributed under the MIT License. See [LICENSE](LICENSE) for details. The license is repository documentation and is not included in the app interface or bundle.

## 👨‍💻 Author

**David Arsénio Martins**

- 🌐 Website: [ividi.dev](https://ividi.dev/)
- 🐙 GitHub: [@VidiPT89](https://github.com/VidiPT89/)

## 🤝 Contributing

Issues and feature requests are welcome on the [issues page](https://github.com/VidiPT89/iSystemMonitor/issues).

---

<p align="center">Developed by <a href="https://ividi.dev/">David Arsénio Martins</a></p>
<p align="center">⭐ If you like this project, give it a star!</p>

# App Store metadata

- **Name:** iVidiSystemMonitor
- **Subtitle:** System stats and memory cleaner
- **Bundle ID / SKU:** dev.ividi.iSystemMonitor / isystemmonitor-mac
- **Category:** Utilities (secondary: Productivity)
- **Price:** Free
- **Copyright:** 2026 David Arsénio Martins
- **Support URL:** https://github.com/VidiPT89/iVidiSystemMonitor
- **Marketing URL:** https://ividi.dev/
- **Privacy policy URL:** https://github.com/VidiPT89/iVidiSystemMonitor/blob/main/PRIVACY.md
- **Age rating:** 4+ (no objectionable content)
- **App Privacy:** Data Not Collected

## Promotional text
Every detail of your Mac, live in the menu bar. Free up memory in seconds, no password needed.

## Description
iVidiSystemMonitor puts your Mac's vital signs in the menu bar and gives you a beautiful dashboard for everything else.

MENU BAR
• Separate items for CPU, GPU, memory, disk, network and battery, each with its own detailed panel
• Turn each item on or off and reorder them as you like

MEMORY CLEANUP
• Quick clean frees memory in a second or two, from the menu bar, the Dock, a keyboard shortcut or a global hotkey
• Deep clean writes pending data to disk, frees memory and shows which apps use the most RAM, helpers included
• Never asks for a password

DASHBOARD
• Overview of processor, memory, storage, network and power
• Per-core CPU load and GPU utilization
• Memory breakdown: apps, wired, compressed, cache and free
• CPU and memory for every open app, plus your background processes
• Seven days of history, with the apps behind the busy moments
• Memory pressure, the level macOS itself uses
• Disk space for every volume, live read and write speeds, eject external disks, and a large file finder
• Download and upload rates, local IP addresses and, on request, your public IP
• Battery level, health, charge cycles and temperature

ALERTS, EXPORT AND WEB ACCESS
• Optional notifications when CPU stays high or memory runs short, naming the app responsible, or when the disk is almost full, the battery is low or the Mac runs hot
• Export history and per-app usage as CSV
• Optional read-only web dashboard and JSON API, protected by a passkey

MADE FOR MACOS
• Native SwiftUI app with smooth animations that respect Reduce Motion
• Light, Dark or System appearance
• English and Portuguese (Portugal)
• Open at login, optional menu-bar-only mode without a Dock icon
• Light on resources: about 2% of one processor core

Everything stays on your Mac. iVidiSystemMonitor collects no data.

Developed by David Arsénio Martins — ividi.dev

## What's New (1.2.0)
• New History section: processor, memory and network over 1 hour, 24 hours or 7 days, and what kept your Mac busy
• Memory pressure, disk read and write speeds, and background processes
• Smarter alerts: they name the app responsible, memory alerts follow macOS's own pressure level, and a full disk no longer alerts every 15 minutes
• Disk sizes now match Finder
• Web access turns off at once, even while paused, and Settings tells you when the port is in use
• Settings (⌘,) opens even when the window is closed
• Much lower processor use while the window is open
• Opening at login stays in the menu bar, without a window in the way
• ⌘1 to ⌘8 jump to each section
• Clear messages when a disk cannot be ejected or a file cannot be moved to the Trash
• Better VoiceOver labels

## Keywords
system monitor,cpu,memory,ram cleaner,menu bar,stats,gpu,battery,network,disk,activity,performance

## Review notes
iVidiSystemMonitor is a system monitor that lives in the menu bar. No account or sign-in is needed.
Memory cleanup ("Quick clean" / "Deep clean") works inside the App Sandbox without any privileged command: the app briefly reserves memory so macOS releases cached files and compresses idle memory, then frees it immediately (capped at half the RAM, about 1–2 seconds). Deep clean then lists the apps using the most memory; "Show" brings an app to the front so the user can quit it.

USE OF com.apple.security.network.server
The app includes a web server that listens for incoming connections, so this entitlement is required. It is the "Web access and API" feature, which serves a read-only dashboard and a JSON API with this Mac's statistics. It is implemented with NWListener (Network framework) and is off by default, so the app does not listen on any port until the user turns it on.
How to test it:
1. Open the app's main window and select Settings in the sidebar.
2. In the "Web access and API" card, turn on "Enable web dashboard and REST API".
3. Click Copy next to Passkey.
4. Click the link shown in the card (http://localhost:8089/). The page opens in the browser, served by the app.
5. Paste the passkey and press Return. Live CPU, memory, network and disk values appear.
By default the server only accepts connections from this Mac. "Allow other devices on the local network" is a separate option, also off by default, for viewing the dashboard from another device. Every API request requires the passkey. Without the entitlement, the App Sandbox blocks the listener and this feature cannot work.

USE OF com.apple.security.network.client
The public IP is fetched from api.ipify.org only when the user presses "Show" in the Network section.

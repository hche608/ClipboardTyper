# ClipboardTyper

[![CI](https://github.com/hche608/ClipboardTyper/actions/workflows/ci.yml/badge.svg)](https://github.com/hche608/ClipboardTyper/actions/workflows/ci.yml)

Type clipboard content as physical keystrokes on macOS — works over RDP where paste is disabled.

## What it does

ClipboardTyper is a macOS menu bar app. It translates clipboard text to US keyboard codes and asks System Events to send them in batches. Use it only where automated typing is permitted.

## Requirements

- macOS 14+, US QWERTY target layout and English input mode
- Accessibility for ClipboardTyper and Automation permission to control System Events
- Optional notification permission for status and errors

## Install

```bash
git clone git@github.com:hche608/ClipboardTyper.git
cd ClipboardTyper
chmod +x build.sh
./build.sh --install
```

The build script produces a proper `.app` bundle at `dist/ClipboardTyper.app`. Pass `--install` to deploy to `/Applications` and launch immediately, or manually copy:

```bash
cp -R dist/ClipboardTyper.app /Applications/
```

## Usage

1. On first launch (or when required permissions are missing), complete the 4-step **Setup & Permissions** wizard (Accessibility, Automation for System Events, optional Notifications, and an in-app Input Test).
2. Copy text to clipboard.
3. Focus the target input field (local or remote desktop).
4. Press hotkey `⌃⌥V` (customizable even before Accessibility is granted).
5. Release all modifiers within 3 seconds. The app waits at least 300 ms before typing.
6. Click the menu bar icon to open the popover control center and choose **Stop Typing** to cancel, switch speed presets, or inspect the last run. Repeated hotkeys are ignored.

Keep the intended field focused. Changing foreground applications stops subsequent batches.
This checks the local process only. It cannot detect a switch between fields, windows or remote
sessions within that process. An already submitted batch cannot be recalled. Return and Tab
are real key actions and can submit forms or move focus. Review the clipboard before starting.

The result counts keys submitted locally, skipped characters and unconfirmed input after
an interruption. A failed batch may have been partially delivered. Verify the destination
before retrying. Local submission does not confirm remote receipt.

### Debug privacy

Opening Debug Events immediately records key events across applications, including readable
characters. While monitoring is active, the window counts down five minutes (including sleep)
before clearing its log and closing. Clicking Stop resets the countdown to five minutes until
you resume or close the window. Close it before entering sensitive text. Copy Log writes to the
system clipboard, which is not cleared on close.

## Features

- ⌨️ Global hotkey trigger (default ⌃⌥V, customizable)
- 🎛 Menu bar popover control center (live status, last run summary, quick speed presets)
- 🛡 4-step permissions & onboarding wizard with in-app input test
- 🎯 Hotkey recorder (press-to-record, not checkbox)
- 🌐 Bilingual UI (Chinese/English, follows system)
- 🔔 Native notifications with app icon
- ⚡ Speed presets (Fast / Balanced / Safe)
- 🛡 Batch key code sending to avoid Sticky Keys
- 🐛 Debug window (event monitor + memory tracker)
- 🚀 Launch at Login (SMAppService)
- 📊 Structured logging via OSLog (filterable in Console.app)

## How it works

```
Clipboard → charToKeyCode mapping (US QWERTY)
         → Batch same-shift chars into one AppleScript call
         → System Events `key code {list} using {shift down}`
         → Focused application or remote desktop client
```

## App Bundle Structure

```
ClipboardTyper.app/
└── Contents/
    ├── Info.plist          (LSUIElement, CFBundleIconFile, bundle ID)
    ├── PkgInfo             (APPL???? marker)
    ├── MacOS/
    │   └── ClipboardTyper  (host architecture binary)
    └── Resources/
        ├── AppIcon.icns    (app icon for Finder/Dock)
        └── AppIcon.png     (fallback for notifications)
```

## Source Structure

```
Sources/
├── main.swift                  # Entry point, NSApplication.accessory policy
├── AppDelegate.swift           # Menu bar, hotkey registration, window management
├── TypingEngine.swift          # Core: batch System Events key code injection
├── Config.swift                # AppConfig persistence (~/.config/ClipboardTyper/)
├── KeyMapping.swift            # US QWERTY char→keyCode table + UCKeyTranslate
├── ManagedWindow.swift         # Window base class for LSUIElement lifecycle
├── MenuPopoverViewController.swift # Menu bar popover control center
├── PermissionManager.swift     # Accessibility, Automation & Notification checks
├── PermissionsWindow.swift     # 4-step wizard; refreshes on app focus, step change, or Refresh
├── StalePermissionCleanup.swift # Reset stale TCC grants when build fingerprint changes
├── HotKeyRecorderWindow.swift  # Press-to-record hotkey customization
├── SpeedSettingsWindow.swift   # Slider-based speed tuning with presets
├── DebugWindow.swift           # Real-time event monitor + memory tracker
├── MemoryMonitor.swift         # mach_task_basic_info resident memory reporter
├── Notification.swift          # UNUserNotificationCenter wrapper
├── Logging.swift               # OSLog Logger instances (app/typing/hotkey)
└── L10n.swift                  # Bilingual Chinese/English UI strings
```

## Configuration

Stored at `~/.config/ClipboardTyper/config.json`:

```json
{
  "keyCode": 9,
  "control": true,
  "option": true,
  "shift": false,
  "command": false,
  "interKeyDelay": 5000,
  "interChunkDelay": 10000,
  "chunkSize": 100,
  "batchSize": 10,
  "shiftToggleDelay": 30000
}
```

| Parameter | Default | Description |
|-----------|---------|-------------|
| `interKeyDelay` | 5000 μs (5ms) | Delay between batches |
| `interChunkDelay` | 10000 μs (10ms) | Extra pause every `chunkSize` chars |
| `chunkSize` | 100 | Characters before extra pause |
| `batchSize` | 10 | Characters per AppleScript call |
| `shiftToggleDelay` | 30000 μs (30ms) | Extra pause on Shift transitions, set by presets |

Legacy files without the Shift delay use 30 ms. Batch and chunk sizes must be positive.
Delays are in microseconds, up to one second each. Invalid files trigger a warning and
defaults for the session. Check the original file before saving new settings.
The speed estimate assumes full batches except at chunk boundaries and includes chunk pauses.
Shift changes, special keys and network delay can reduce actual throughput.

## Known limitations

- Unsupported characters, including Chinese characters and emoji, are skipped and counted. CRLF, LF and CR each produce one Return.
- US QWERTY mapping is fixed. A different target layout or active IME can change the output.
- The build uses local ad-hoc signing. macOS may require new permissions or re-enabling Launch at Login after a rebuild or move. On launch with a new build fingerprint, the app automatically resets stale Accessibility and Automation TCC records from prior builds before prompting again.

## Build and test

Use a Swift 6.0+ toolchain with Xcode 16 or later and the macOS SDK. The package uses Swift 5 language mode.

```bash
swift test
./build.sh
zsh scripts/test-install.sh
```

Tests record key requests in memory. The installer check stages the built bundle in a temporary
directory, simulates failures and never launches the app. Actual installation is opt-in via
`./build.sh --install`. The installer verifies the staged bundle before replacing the existing
app and restores the old copy if replacement or the launch request fails.

CI tests pull requests and pushes to main/master. A pushed v* tag releases the same ZIP
that passed the build job. See [v1](PasteSimulator-v1.md) and [v2](PasteSimulator-v2.md)
for historical designs and experiments.

## License

MIT

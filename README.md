# DS ByteControl

Sharing internet from your phone to your Mac? See current data transfer and usage for the day and month. A free, open-source app.

[![Latest release](https://img.shields.io/github/v/release/dstudiolabs/ds-bytecontrol?label=download&color=C6F43F&labelColor=0E0F12)](https://github.com/dstudiolabs/ds-bytecontrol/releases)
[![macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-0E0F12)](#macos)
[![Windows 10/11](https://img.shields.io/badge/Windows-10%20%7C%2011-0E0F12)](#windows)
[![License: MIT](https://img.shields.io/badge/license-MIT-0E0F12)](LICENSE)

**Download for macOS:** [DS-ByteControl.dmg](https://github.com/dstudiolabs/ds-bytecontrol/releases/latest/download/DS-ByteControl.dmg) · **for Windows:** [DS-ByteControl-Setup.exe](https://github.com/dstudiolabs/ds-bytecontrol/releases/latest/download/DS-ByteControl-Setup.exe) · [all files](https://github.com/dstudiolabs/ds-bytecontrol/releases)

<p align="center">
  <img src="docs/en-06-settings-general.png" width="49.1%" alt="DS ByteControl — settings: general" title="DS ByteControl — settings: general">
  <img src="docs/en-01-onboarding-welcome.png" width="37.6%" alt="DS ByteControl — first-run setup: welcome" title="DS ByteControl — first-run setup: welcome">
</p>
<p align="center">
  <img src="docs/en-03-panel-phone.png" width="19.6%" alt="DS ByteControl — menu bar panel (phone hotspot)" title="DS ByteControl — menu bar panel (phone hotspot)">
  <img src="docs/en-05-panel-offline.png" width="20.7%" alt="DS ByteControl — menu bar panel (offline)" title="DS ByteControl — menu bar panel (offline)">
</p>

Running your Mac off a phone hotspot during power cuts or on the road? See how much data it downloads and uploads right now, today and this month. Updates and iCloud are counted too.

## Features

- **See background transfers** — The menu bar shows how much your Mac is downloading and uploading right now: browser, updates, iCloud. Data over VPN is counted once; AirDrop isn’t counted.
- **The last minute on a graph** — Open the panel to see how download and upload changed over the last minute, plus today’s peak speed.
- **Day, month and past months** — Totals for today and this month, plus a history of past months — up to 3 years. All of your Mac’s connections are counted.
- **See that you’re on your phone’s internet** — The app shows how your Mac is connected: phone via USB, Wi‑Fi (phone hotspot) or Bluetooth, regular Wi‑Fi or cable. On mobile data, an orange line appears: “Mobile data — keep an eye on your plan”.
- **Three menu bar modes** — Speed always next to the icon, only when something is downloading, or just the icon — whatever suits you.
- **No test downloads** — Once a second, the app reads the counters macOS already keeps. It downloads nothing to measure and can’t see which sites you open.

17 interface languages (follows the system, switchable in Settings), light and dark theme, built-in update check.
Everything runs on your computer — no accounts, no servers of ours.

## Install

### macOS

**Download:** [DS-ByteControl.dmg](https://github.com/dstudiolabs/ds-bytecontrol/releases/latest/download/DS-ByteControl.dmg) (or [DS-ByteControl.zip](https://github.com/dstudiolabs/ds-bytecontrol/releases/latest/download/DS-ByteControl.zip)) from the [latest release](https://github.com/dstudiolabs/ds-bytecontrol/releases) or from
[dstudio.com.ua/soft/ds-bytecontrol](https://dstudio.com.ua/soft/ds-bytecontrol/). Open the .dmg and drag **DS ByteControl** to Applications.
The app is signed with a Developer ID and notarized by Apple.

**Homebrew:**

```sh
brew tap dstudiolabs/tap
brew trust dstudiolabs/tap   # Homebrew 5 asks to trust third-party taps once
brew install --cask ds-bytecontrol
```

Requires macOS 14.0 or later, Apple Silicon or Intel.

### Windows

**Download:** [DS-ByteControl-Setup.exe](https://github.com/dstudiolabs/ds-bytecontrol/releases/latest/download/DS-ByteControl-Setup.exe) — installs for the current user, no admin rights needed.
Also: [DS-ByteControl-Portable.zip](https://github.com/dstudiolabs/ds-bytecontrol/releases/latest/download/DS-ByteControl-Portable.zip) (portable, settings next to the program) and
[DS-ByteControl.msi](https://github.com/dstudiolabs/ds-bytecontrol/releases/latest/download/DS-ByteControl.msi) (per-user, for company deployment via GPO/Intune).

Requires Windows 10 or 11, 64-bit. The Windows build is not code-signed yet, so SmartScreen may say
“Windows protected your PC” — click **More info → Run anyway**. Checksums: `SHA256SUMS-windows.txt` in the
[latest release](https://github.com/dstudiolabs/ds-bytecontrol/releases). The app checks for updates itself.

## Build from source

This repository holds the macOS app. Needs Xcode Command Line Tools (`xcode-select --install`) and Python 3 —
no Xcode project, no SwiftPM.

```sh
git clone https://github.com/dstudiolabs/ds-bytecontrol.git
cd ds-bytecontrol
bin/build.sh traffic               # → build/traffic/DS ByteControl.app
bin/build.sh traffic --universal   # arm64 + x86_64
```

Without a signing certificate the app is signed ad-hoc (`SIGN_ID=-`); set `SIGN_ID="Developer ID Application: …"` to use yours.

Layout: `traffic/` — the app (`app.conf`, `Sources/`, `i18n/`), `DStudioKit/` — the shared base of DStudio apps
(theme, onboarding, settings, permissions, components, updates), `tools/strings.py` — builds the localizations and stops
the build if a string is missing in any language.

## License

[MIT](LICENSE) © 2026 DStudio. Made in [DStudio](https://dstudio.com.ua) — more free apps: <https://dstudio.com.ua/soft>.

## Українською

**DS ByteControl** — Роздаєте інтернет із телефона на Mac? Бачте поточну передачу даних і витрати за день та місяць. Безкоштовна програма з відкритим кодом.

- macOS 14.0+ (Apple Silicon і Intel): [DS-ByteControl.dmg](https://github.com/dstudiolabs/ds-bytecontrol/releases/latest/download/DS-ByteControl.dmg) (або [.zip](https://github.com/dstudiolabs/ds-bytecontrol/releases/latest/download/DS-ByteControl.zip)).
- Через Homebrew: `brew tap dstudiolabs/tap && brew trust dstudiolabs/tap && brew install --cask ds-bytecontrol`
- Windows 10/11 (64-біт): [DS-ByteControl-Setup.exe](https://github.com/dstudiolabs/ds-bytecontrol/releases/latest/download/DS-ByteControl-Setup.exe) — без прав адміністратора; також [портативний .zip](https://github.com/dstudiolabs/ds-bytecontrol/releases/latest/download/DS-ByteControl-Portable.zip) і [.msi](https://github.com/dstudiolabs/ds-bytecontrol/releases/latest/download/DS-ByteControl.msi) для компаній. Підпису Windows поки немає — SmartScreen може попередити: «Докладніше» → «Виконати в будь-якому разі».
- Сторінка програми: <https://dstudio.com.ua/soft/ds-bytecontrol/>

Безкоштовно, відкритий код (MIT). Працює на вашому комп’ютері, без наших серверів.

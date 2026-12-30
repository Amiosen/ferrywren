<p align="center">
  <img src="docs/icon.png" width="128" alt="">
</p>

<h1 align="center">Ferrywren</h1>

<p align="center">A small, fast, native macOS proxy client built on <a href="https://sing-box.sagernet.org">sing-box</a>.</p>

<p align="center"><img src="docs/main.jpg" width="820" alt="Main window: server list and connect button"></p>

## Features

- Native SwiftUI window and menu bar panel: connect and switch servers from either
- System proxy mode, or TUN mode to capture the whole Mac
- Subscriptions and share links: VLESS, VMess, Trojan, Shadowsocks, Hysteria2, TUIC, sing-box JSON
- One-click "fastest server", latency tests, favorites, groups per subscription
- Country routing presets (Iran, China, Russia), ad and malware blocking
- Your own rules by domain, IP or app
- TLS fragment, multiplex and custom DNS

Clash YAML subscriptions are not supported yet.

## Install

Needs an Apple Silicon Mac with macOS 14 or later.

1. Download `Ferrywren.dmg` from [Releases](https://github.com/Amiosen/ferrywren/releases) and drag the app to Applications.
2. The app is not notarized by Apple, so the first launch is blocked. Open
   **System Settings → Privacy & Security** and choose **Open Anyway**.

## TUN mode

Capturing all traffic needs root, so macOS asks for your password each time the
core starts in TUN mode. Nothing is installed: the root process exits when you
disconnect or quit the app.

## Build from source

Needs Go 1.27 and the Command Line Tools. Xcode is not required.

```sh
git clone --recurse-submodules https://github.com/Amiosen/ferrywren
cd ferrywren
./build-app.sh
open macos/build/Ferrywren.app
cd core && go test ./...
```

- `core/`: Go, with routing presets, share-link parsing and config building
- `core/sing-box/`: [KaringX/sing-box](https://github.com/KaringX/sing-box) (submodule)
- `macos/`: the SwiftUI app

## فارسی

Ferrywren یک کلاینت پروکسی سبک و سریع برای مک است که روی sing-box ساخته شده:
قوانین مسیریابی آماده برای ایران، مسدودسازی تبلیغات، حالت TUN، تست سرعت و
انتخاب سریع‌ترین سرور، و کنترل از نوار بالای مک.

برای نصب، فایل `Ferrywren.dmg` را از بخش Releases بگیر. چون اپ توسط اپل تأیید
نشده، بار اول از **System Settings → Privacy & Security** گزینه‌ی **Open Anyway**
را بزن.

## Credits and license

Routing presets and rule sets come from [Karing](https://github.com/KaringX/karing)
and [karing-ruleset](https://github.com/KaringX/karing-ruleset), see
[core/data/LICENSE-karing.md](core/data/LICENSE-karing.md). Ferrywren is not
affiliated with Karing. Licensed under [GPL-3.0-or-later](LICENSE).

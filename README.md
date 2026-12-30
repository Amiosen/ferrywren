# Ferrywren

A native proxy client built on sing-box. macOS first.

- `core/` — Go: routing presets, share-link parsing and config building
- `core/sing-box/` — [KaringX/sing-box](https://github.com/KaringX/sing-box) (submodule)
- `macos/` — SwiftUI app (window and menu bar panel)

```sh
git submodule update --init
./build-app.sh         # needs Go 1.27 and Command Line Tools, no Xcode
open macos/build/Ferrywren.app
cd core && go test ./...
```

## TUN mode

Capturing all traffic needs root, so macOS asks for your password each time the
core starts in TUN mode. Nothing is installed: the root process exits when you
disconnect or quit the app. Only approve it for a build you trust.

## Credits and license

Routing presets and rule sets come from [Karing](https://github.com/KaringX/karing)
and [karing-ruleset](https://github.com/KaringX/karing-ruleset).
See `core/data/LICENSE-karing.md`. Ferrywren is licensed under GPL-3.0-or-later
and is not affiliated with Karing.

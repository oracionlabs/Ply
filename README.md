# Ply

Free Mac window switcher from [OracionLabs](https://oracionlabs.com). Hold ⌘Tab
to cycle **windows** with thumbnails, search, and focus history.

**Product page:** https://oracionlabs.com/ply/

Clean-room OracionLabs utility. Inspired by AltTab-style switching — not a fork
and not affiliated with that project.

## Download

Grab the latest zip from the [product page](https://oracionlabs.com/ply/), move
`Ply.app` into Applications, then:

1. Right-click → **Open** the first time (until builds are notarized).
2. Enable **Input Monitoring**, **Accessibility**, and **Screen Recording** for Ply.
3. **Relaunch** from the menu bar.
4. Hold **⌘Tab** (⌥Tab works as a fallback).

## Build from source

Requires Command Line Tools (or Xcode) and macOS 15+.

```bash
cd ~/oracionlabs/Ply
./build.sh
open /Applications/Ply.app
```

`build.sh` compiles, signs with `Ply Local Signing` when available, and installs
to `/Applications/Ply.app`.

## License

Free for personal and commercial use. © OracionLabs.

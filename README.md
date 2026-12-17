# Ply

Free Mac window switcher from [OracionLabs](https://oracionlabs.com).

**Product:** https://oracionlabs.com/ply/  
**Releases:** https://github.com/oracionlabs/Ply/releases

Hold ⌘Tab to cycle **windows** (not just apps), with a Mac-style icon strip and a large preview underneath. Browser profile names show on chips, including Safari and Edge. Search stays visible and accepts IME. F toggles fullscreen, X hides a window from Ply. `[` and `]` toggle current Space and current display. Group by app, dual monitors, other Spaces, Stage Manager. No telemetry.

Clean-room OracionLabs app. Inspired by AltTab-style switching — not a fork and not affiliated with that project.

## Install (Homebrew)

```bash
brew tap oracionlabs/ply
brew install --cask ply
```

Upgrade later:

```bash
brew update
brew upgrade --cask ply
```

## Install (zip)

1. Download the latest zip from [Releases](https://github.com/oracionlabs/Ply/releases).
2. Move `Ply.app` into Applications.
3. Right-click → **Open** the first time (not Apple-notarized yet).
4. Enable **Input Monitoring**, **Accessibility**, and **Screen Recording**. Allow **Automation** if macOS asks so Ply can raise Music’s Mini Player.
5. Relaunch from the menu bar, then hold **⌘Tab**.

## Build from source

Requires Command Line Tools (or Xcode) and macOS 15+ on Apple silicon or Intel.

```bash
./build.sh
open /Applications/Ply.app
```

## Release (maintainers)

Bumps version (optional), builds, uploads a GitHub release, updates the Homebrew
cask SHA, and refreshes the landing-page zip constants:

```bash
./scripts/release.sh          # current Info.plist version
./scripts/release.sh 1.1.1    # set version then release
```

Needs `gh` authenticated as OracionLabs and the sibling repos
`../homepage` + `../homebrew-ply`. Then commit/push homepage if prompted.

## License

MIT © OracionLabs

# Ply — product

## Positioning

Free Mac window switcher from OracionLabs. Hold ⌘Tab to cycle windows (not just
apps) with thumbnails, search, and most-recently-used history. Clean-room
utility inspired by AltTab-style UX — not a fork, not affiliated.

## Offer

- **Price:** Free forever (personal and commercial use)
- **Platform:** macOS 15+ Apple silicon and Intel
- **Distribution:** Zip from https://oracionlabs.com/ply/
- **Privacy:** No telemetry, no account, switching does not call the network

## Permissions

| Permission | Why |
| --- | --- |
| Input Monitoring | ⌘Tab event tap |
| Accessibility | Focus / close / minimize / zoom |
| Screen Recording | Thumbnail stills |
| Automation | Raise Music windows, including Mini Player |

## Public release notes

- Landing page lives in `oracionlabs/homepage` at `/ply/`
- Download artifact: `public/downloads/Ply-<version>.zip` (+ `Ply-latest.zip`)
- Notarization / Sparkle auto-update blocked until Apple Developer ID
- Gatekeeper: first open via right-click → Open until notarized

## Non-goals

- Mac App Store sandbox
- Replacing Mission Control
- Using AltTab name, icon, or GPL source

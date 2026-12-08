# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

Friends and family gathered together in person (couch, table, hangout, travel) on their own iPhones who want to jump into 2–8 player local Wi-Fi or Bluetooth party rounds in seconds, with zero accounts, zero internet dependency, and no lobby friction. Secondary mode: the same players launching quick 1-player arcade or brain-training rounds between group sessions.

## Product Purpose

**Minigames** is a native iOS 17+ local multiplayer party and brain-training game suite hosting 15 deterministic minigames in a single lightweight sideloaded app. Success on the main screen means a group of friends in the same room can immediately pick their character, open a 4-letter host room or join a friend's room within seconds, and still discover and launch any of the 15 solo games cleanly without clutter.

## Positioning

Host-authoritative, clock-synchronized peer-to-peer local multiplayer (MultipeerConnectivity over Wi-Fi and Bluetooth) with **strictly joined human players and zero CPU bots**, shared deterministic seeds so every player faces the exact same board/crowd/sequence, and on-device Apple Vision face cropping that turns friends' group photos into uniform playable portraits inside *Wanted!*.

## Operating Context

- Played on personal iPhones (iPhone SE `375×667` through Pro/Max viewports) in portrait orientation, indoors and out, often in lively dimly lit or sunlit rooms where people look at each other's screens and call out a 4-letter room code aloud.
- Distributed via GitHub Releases `.ipa` builds installed through sideloaders (FlareStore, AltStore, SideStore) with in-app update checking, `.ipa` download handoff, and an AltStore/FlareStore `source.json` feed (`docs/source.json`).
- Built via XcodeGen (`project.yml`, Swift 5.10, `SWIFT_STRICT_CONCURRENCY: targeted`, Xcode 16.0) and verified on macOS GitHub Actions runners (unit tests, multi-device `SwiftUILayoutTests`, and live iOS Simulator `MinigamesUITests`).

## Capabilities and Constraints

- **15 games across 3 collections:**
  - *Arcade Classics (3):* `Wanted!` (timed observation, supports custom photos), `Timber!` (30s reflex tree chop), `Mathletics` (60s live mental math race).
  - *Lumosity Brain Gym (6):* `Speed Match` (timed), `Memory Matrix` (3 lives, untimed), `Lost in Migration` (timed, swipe-only), `Color Match` (timed), `Chalkboard` (timed), `Ebb & Flow` (timed, swipe-only).
  - *DS Brain Age Classics (6, rated 20–80 Brain Age):* `Low to High` (sequential `1…N`, tap `1` to hide, 3 lives, untimed), `Head Count` (3 lives, untimed), `Triangle Math` (timed), `Connect Maze` (timed), `Number Cruncher` (timed), `Time Lapse` (timed).
- **Playable roster:** 4 built-in characters (`Mario`, `Luigi`, `Peach`, `Yoshi`) with procedurally rendered portraits (`CharacterSpriteRenderer` / `CharacterPortraitCache`).
- **Custom Face Studio:** On-device Vision face detection, straightening, segmentation cutout, and uniform scaling for `Wanted!` decks.
- **Audio & haptics:** Toggleable sound (`home.soundButton`), zero-latency haptics via `ArcadeFeedback`.
- **In-app updater:** Shows installed version (`v1.0.x`), surfaces an update banner when a newer GitHub Release exists, downloads/hands off `.ipa` to FlareStore. `apple-magnifier` must never be added to `LSApplicationQueriesSchemes`.
- **Automated XCUITest contract (`Tests/MinigamesUITests/MinigamesUITests.swift`):** Must preserve all existing `accessibilityIdentifier` values and mathematically zero overlapping, in-bounds frames on the initial un-scrolled Home viewport (`home.titleBlock`, `home.soundButton`, `home.updateButton`, `character.mario`, `character.luigi`, `character.peach`, `character.yoshi`, `home.createRoomButton`, `home.joinRoomButton`, `home.playSoloHeader`) and all scrollable game/sheet buttons (`home.soloButton`, `home.faceStudioButton`, `home.timberSoloButton`, `home.mathleticsSoloButton`, `home.lumosityHeader`, `home.brainAgeHeader`, `home.<id>SoloButton`). Must respect `-UITEST_QUIESCE` by pausing looping animations/timers.
- **No external runtime image/font assets currently checked in** beyond app icon (`Sources/App/Assets.xcassets`) and procedural SwiftUI/UIKit renderers; any new raster assets must live inside `Sources/App/Assets.xcassets` or bundle cleanly via `project.yml`.

## Brand Commitments

- Product name: **Minigames**.
- Active player-facing roster names: Mario, Luigi, Peach, Yoshi (from existing codebase).
- Authentic game rule labels: distinguish untimed 3-lives games (`Memory Matrix`, `Low to High`, `Head Count`) from timed games, and preserve the DS Brain Age 20–80 rating range.

## Evidence on Hand

- Live SwiftUI codebase under `Sources/` (engines, P2P multiplayer, audio/haptics, Vision face processor, `HomeView`, `LobbyView`, `FaceStudioView`, `UpdateSheetView`, `BrainGameChrome`, `BrainGameHostView`).
- Automated test suites under `Tests/MinigamesTests/` and `Tests/MinigamesUITests/MinigamesUITests.swift`.
- Published release feed in `docs/source.json` (no marketing testimonials, App Store ratings, or external user counts exist — do not fabricate any).
- Note on local verification environment: development runs on Windows without `swift`/`xcodebuild`/iOS Simulator; native screenshots and XCUITests run on macOS GitHub Actions CI.

## Product Principles

1. **Friends-first immediacy:** Hosting or joining a local room is the dominant action the moment the app opens; solo games remain fast to reach without crowding out party setup.
2. **Same screen, same rules, zero bots:** Communicate clearly that multiplayer is live human play in the room on shared boards — no filler bots or fake online lobbies.
3. **Zero-friction setup:** Picking a character, launching a room, adding friends' faces, and updating the app take one or two obvious taps.
4. **Honest game mechanics:** Surface real differences (timed vs 3 lives, swipe vs tap, custom photo support, Brain Age rating) directly so players know what they're launching.

## Accessibility & Inclusion

- Minimum 44×44 pt effective touch targets on primary controls with clear spacing for fast party handoffs.
- High-contrast text/icon pairings (WCAG AA+) readable in both dim living rooms and bright outdoor light.
- Honor `-UITEST_QUIESCE` and Reduce Motion preferences across all looping/ambient motion.

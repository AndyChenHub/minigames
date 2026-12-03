# Minigames (iOS) — Featuring **WANTED!**

A native SwiftUI iOS party-minigames platform built for **zero perceived latency**, **race-free local peer-to-peer multiplayer**, **automatic GitHub Actions iOS `.ipa` builds**, and **straight-from-GitHub auto-updates** (SideStore / AltStore / TrollStore).

---

## Featured Minigame #1: **WANTED!**

Inspired by the classic *New Super Mario Bros. DS* **Wanted!** ("Find Luigi") minigame — upgraded so **you and your friends ARE the faces in the crowd**:

- **Custom Face Studio (`Vision` + `CoreImage`)**:
  - Upload multiple photos at once (single portraits or group photos) or snap a quick selfie.
  - Apple Vision (`VNDetectFaceLandmarksRequest`) automatically detects every face, straightens tilted heads using eye-line roll geometry, balances luminance, removes cluttered backgrounds (`VNGeneratePersonSegmentationRequest` + feathered head oval), and **refines every face into an identical `256×256` head proportion**.
  - Uploaded faces are **automatically active** in *Wanted!* and transparently synced (content-hashed via SHA-256) to connected friends in your room!
- **Escalating Competitive Levels (1–10+ Endless)**:
  - **Lv. 1 Warmup** → **Lv. 2 Crowded** → **Lv. 3 Conveyor Lanes** → **Lv. 4 Bounce House** → **Lv. 5 Carousel Orbit** → **Lv. 6 Blackout! (Sweeping Spotlights)** → **Lv. 7 Crossfire** → **Lv. 8 Vortex** → **Lv. 9 Frenzy** → **Lv. 10+ Grandmaster Endless Scaling**.
  - Deterministic **anti-occlusion fairness** ensures the target face is never completely buried at spawn.
- **Speed-Based Scoring & Classic Arcade Polish**:
  - Points scale with level difficulty, exponential reaction-speed bonus, and consecutive clean find streaks (up to `2.0×`).
  - Authentic golden WANTED poster top header, dark crowd stage, 0ms touch-down hit detection, freeze-frame spotlight target reveal, and synthesized retro arcade SFX + haptics.

---

## Zero-Latency & Zero-Concurrency-Issue Architecture

| Challenge | How Minigames Solves It |
| --- | --- |
| **Perceived Latency** | Deterministic analytical board engine (`SplitMix64` + stateless triangle-wave/orbit math) runs locally at 60/120Hz via SwiftUI `Canvas`. Touch-down hit detection fires on frame 0 with instant local feedback — zero per-frame network packets! |
| **Network Lag & Clock Skew** | Direct local Wi-Fi AWDL / Bluetooth (`MultipeerConnectivity`) with no cloud hop, paired with an NTP-style min-RTT monotonic `ClockSynchronizer` (`ProcessInfo.systemUptime`) achieving ~1–3ms sync accuracy. |
| **Concurrency & Double-Wins** | All round arbitration lives inside a single Swift `actor` (`MatchArbiter`) with monotonic `epoch` & `roundIndex` guards. Near-simultaneous taps enter an atomic 35ms fairness tie-break window, verify hits deterministically on the host, and commit **strictly one winner** per round. |
| **Face Sync Overhead** | Faces are deduplicated by SHA-256 content hash in the lobby so only missing 256×256 PNGs transfer (~15–25 KB each). |

---

## Automatic GitHub Deployment & Straight-from-GitHub Updates

Every push to `main` runs [`.github/workflows/ios-release.yml`](.github/workflows/ios-release.yml) on `macos-15`:

1. Generates `Minigames.xcodeproj` cleanly via **XcodeGen** (`project.yml`).
2. Runs the full **XCTest suite** (including 64-way concurrent race storm tests) on an iOS Simulator.
3. Builds an unsigned Release `.ipa` (`Minigames-<version>.ipa` & `Minigames-latest.ipa`) and creates a **GitHub Release**.
4. Generates an AltStore / SideStore v2 feed (`source.json`) and mobile install portal (`index.html`) and deploys them to **GitHub Pages**.

### One-Time GitHub Setup (2 Minutes)
1. Push this repository to `https://github.com/AndyChenHub/minigames`.
2. On GitHub, open **Settings → Pages** and set **Source** to **GitHub Actions**.
3. Wait ~3–4 minutes for the first workflow run in the **Actions** tab to finish green.

### Installing & Updating Straight from GitHub on iPhone (Zero Setup Required!)
- **SideStore / AltStore Source URL**: `https://raw.githubusercontent.com/AndyChenHub/minigames/main/docs/source.json`
- **GitHub Releases (.IPA direct downloads)**: `https://github.com/AndyChenHub/minigames/releases`
- **In-App Updater**: Tap the version pill (`v1.0.x`) at the top-right of the Home screen anytime. The app checks both `docs/source.json` and the GitHub Releases API, displays the latest changelog, and gives 1-tap buttons to update via **SideStore**, **AltStore**, **TrollStore**, or direct `.IPA` download!
- *(Optional)* Enable **Settings → Pages → Source: GitHub Actions** if you also want the standalone web install page at `https://andychenhub.github.io/minigames/`.

---

## Project Layout

```text
Sources/
├── App/                 # App entry point, AppState, Info.plist, AppIcon assets
├── Core/
│   ├── Audio/           # Procedural AVAudioEngine retro SFX + UIKit haptics
│   ├── FaceProcessing/  # Vision landmark cropping, person segmentation, FaceStore
│   ├── Math/            # Cross-device SplitMix64 PRNG & analytical wave physics
│   ├── Models/          # Extensible MinigameCatalog, Player & Face models
│   └── Updates/         # Straight-from-GitHub SemVer release & source.json updater
├── Multiplayer/         # WireProtocol, ClockSynchronizer, MatchArbiter actor, P2P session
├── Minigames/
│   └── Wanted/          # Wanted! config, deterministic board engine, ViewModel & SwiftUI views
└── UI/                  # Home hub, Custom Face Studio, Local P2P Lobby, Update Center
Tests/MinigamesTests/    # Determinism, fairness, clock sync, SemVer & concurrency stress tests
scripts/                 # 1024x1024 app icon generator & AltStore/GitHub Pages generator
```

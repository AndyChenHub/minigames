---
version: 1
slug: "sources-ui-homeview-swift"
primary_target: "Sources/UI/HomeView.swift"
related_targets: ["Sources/UI/Theme.swift","Sources/UI/CharacterPickerStrip.swift","Sources/UI/GameCountdownOverlay.swift","Sources/UI/LobbyView.swift","Sources/UI/FaceStudioView.swift","Sources/UI/UpdateSheetView.swift"]
---

# Surface Brief: HomeView (Main Page)

- **Target:** `Sources/UI/HomeView.swift` (with supporting palette tokens in `Sources/UI/Theme.swift` and sheet harmony across `LobbyView`, `FaceStudioView`, `UpdateSheetView`, `CharacterPickerStrip`, `GameCountdownOverlay`)
- **Visitor mode:** `operate` (code-led native iOS 17+ SwiftUI launch screen)
- **Audience & job:** Friends and family gathered in person (2–8 players) opening the app on iPhones to pick their character and immediately create or join a local Wi-Fi/Bluetooth party room; secondary job is launching any of the 15 solo games.
- **Constraints:** Preserve every XCUITest `accessibilityIdentifier`, initial-viewport zero-overlap bounds across iPhone SE (`375×667`) and iPhone 16 Pro (`393×852`), downward-only `scrollUntilHittable` order (`soloButton` → `faceStudioButton` → `timberSoloButton` → `mathleticsSoloButton` → `speedMatchSoloButton` → `lowToHighSoloButton`), `-UITEST_QUIESCE` animation pausing, Reduce Motion, and no loaded ray/Rising-Sun motifs.

## Direction contract

**THESIS:** Turn the party-game home screen into a full-bleed vertical spotlight stage where friends' characters and party room controls own the entire first viewport, refusing the category-default dark-navy dashboard of stacked utility cards and our discarded `v1.0.37` cobalt console shell.

**OWN-WORLD:** Void obsidian ground (`#0A0A0A` / `#121316`), slate secondary surfaces (`#1C1E25` / `#262A34`), subtle film-grain and ambient bokeh depth, warm sunlit amber-to-ember hero glow (`#F59E0B` → `#B83B0E`) that subtly shifts accent wash with the selected character, sand-parchment accents (`#C7B9A6` / `#F3EDE0`) with vermilion hanko ink (`#CE2E2E`) for Brain Age, pure-white floating right-edge monoline SF Symbol rail, solid pure-white primary actions paired with hairline 1px white-bordered secondary actions, and condensed SF Pro display headlines over smooth multi-stop bottom scrims.

**STORY:** A player opening the app at a hangout immediately sees this is a live in-person party game with zero bots, taps their fighter chip to pull Mario, Luigi, Peach, or Yoshi into the center spotlight, hits **Create a room** or **Join room** right under their thumb, or scrolls down into full-bleed vertical game posters and the 15-title library.

**FIRST VIEWPORT:** Edge-to-edge glowing atmospheric canvas filling 100% of the initial screen height; top bar anchors the condensed `Minigames` title left and quiet `2–8 local Wi-Fi` status right; middle stage floats the live character constellation left-of-center (selected character large in focus ring, friends and custom faces orbiting calmly) beside a pure-white vertical right action rail (`Sound`, `Faces`, `v1.0.x`, `Play`); smooth dark bottom scrim anchors condensed headline `Play together, no bots.`, 1-line subcopy, 4 horizontal 44pt character chips, side-by-side solid-white `Create a room` and bordered `Join room` thumb-zone buttons, and the bottom `Solo games` cue with downward indicator.

**FORM:** Full-Bleed Party Stage (`pop-culture-shelf-vertical-video-feed-surface`), dealt position 4 of Round 2 (`--reroll 1 --register bolder`, verdict `competitive`), chosen by the user (`seed:54b84a7e0edff747`). HTML sketch reference: `.impeccable/mocks/decision/r1-feed.html`. Quality-bar references: `.impeccable/reference/vertical-feed-hero.webp`, `.impeccable/reference/vertical-feed-board.webp`.

**SIGNATURE INTERACTION & MOTION:** Tapping a character chip springs that fighter into the center spotlight ring, smoothly cross-fading the ambient stage glow toward the character's palette while surrounding portraits drift gently on a `TimelineView` loop (frozen cleanly under `-UITEST_QUIESCE` and `accessibilityReduceMotion`).

**FINISH:** unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance

---
name: Minigames
description: Full-bleed vertical party stage on obsidian void with warm character-reactive glow and archival notebook brain drills.
world: "pop-culture-shelf-vertical-video-feed-surface"
colors:
  stage-white: "#F5F6F8"
  stage-ink: "#0A0A0C"
  stage-amber: "#F59E0B"
  stage-ember: "#C2410C"
  mario-wash: "#D97706"
  accent-gold: "#FFBE2E"
  accent-sky: "#3EA8FF"
  accent-mint: "#2ED47A"
  accent-coral: "#FF5252"
  stamp-vermilion: "#BE2626"
  low-to-high-ochre: "#92400E"
  void-obsidian: "#0A0A0A"
  ink-surface: "#121316"
  surface-raised: "#1B1D22"
  surface-elevated: "#252830"
  surface-well: "#0F1013"
  slate-surface: "#1E2026"
  mist-glow: "#2A2F39"
  fog-steel: "#5A6472"
  dusk-muted: "#8B857E"
  text-secondary: "#C2BCB4"
  sand-parchment: "#C7B9A6"
  paper-archival: "#F3EDE0"
  paper-ink: "#16181D"
  paper-muted: "#52514E"
typography:
  display:
    fontFamily: "SF Pro, -apple-system, system-ui, sans-serif"
    fontSize: "39px"
    fontWeight: 900
    lineHeight: 0.96
    letterSpacing: "-0.008em"
    fontVariation: "'wdth' 75"
  brand:
    fontFamily: "SF Pro, -apple-system, system-ui, sans-serif"
    fontSize: "27px"
    fontWeight: 900
    lineHeight: 1.05
    letterSpacing: "0.022em"
    fontVariation: "'wdth' 75"
  poster-title:
    fontFamily: "SF Pro, -apple-system, system-ui, sans-serif"
    fontSize: "32px"
    fontWeight: 900
    lineHeight: 1.02
    letterSpacing: "0em"
    fontVariation: "'wdth' 75"
  section-heading:
    fontFamily: "SF Pro, -apple-system, system-ui, sans-serif"
    fontSize: "24px"
    fontWeight: 900
    lineHeight: 1.12
    letterSpacing: "0em"
    fontVariation: "'wdth' 75"
  serif-heading:
    fontFamily: "New York, Georgia, serif"
    fontSize: "25px"
    fontWeight: 700
    lineHeight: 1.12
    letterSpacing: "0em"
  body:
    fontFamily: "SF Pro Text, -apple-system, system-ui, sans-serif"
    fontSize: "13.5px"
    fontWeight: 400
    lineHeight: 1.35
    letterSpacing: "0em"
  label:
    fontFamily: "SF Pro Text, -apple-system, system-ui, sans-serif"
    fontSize: "11px"
    fontWeight: 600
    lineHeight: 1.15
    letterSpacing: "0em"
rounded:
  xs: "8px"
  sm: "12px"
  md: "13px"
  lg: "15px"
  card-paper: "16px"
  card-tile: "17px"
  poster: "20px"
  pill: "9999px"
spacing:
  xs: "6px"
  chip-gap: "7px"
  sm: "10px"
  md: "12px"
  gutter: "16px"
  stage-x: "18px"
  section: "20px"
  footer: "40px"
components:
  button-primary:
    backgroundColor: "{colors.stage-white}"
    textColor: "{colors.stage-ink}"
    rounded: "{rounded.md}"
    height: "52px"
    padding: "0 18px"
  button-primary-compact:
    backgroundColor: "{colors.stage-white}"
    textColor: "{colors.stage-ink}"
    rounded: "{rounded.md}"
    height: "48px"
    padding: "0 16px"
  button-secondary:
    backgroundColor: "{colors.ink-surface}"
    textColor: "{colors.stage-white}"
    rounded: "{rounded.md}"
    height: "52px"
    padding: "0 16px"
  chip-character:
    backgroundColor: "{colors.slate-surface}"
    textColor: "{colors.stage-white}"
    rounded: "{rounded.pill}"
    height: "44px"
    padding: "0 8px"
  chip-character-selected:
    backgroundColor: "{colors.stage-white}"
    textColor: "{colors.stage-ink}"
    rounded: "{rounded.pill}"
    height: "44px"
    padding: "0 8px"
  card-brain-gym:
    backgroundColor: "{colors.ink-surface}"
    textColor: "{colors.stage-white}"
    rounded: "{rounded.card-tile}"
    height: "152px"
    padding: "13px"
  card-brain-age:
    backgroundColor: "{colors.paper-archival}"
    textColor: "{colors.paper-ink}"
    rounded: "{rounded.card-paper}"
    height: "150px"
    padding: "12px 12px 12px 18px"
  row-inline-hairline:
    backgroundColor: "{colors.ink-surface}"
    textColor: "{colors.stage-white}"
    rounded: "{rounded.lg}"
    height: "58px"
    padding: "0 14px"
---

# Design System: Minigames

## Overview

**Creative North Star: "The Full-Bleed Party Stage"**

Minigames replaces the utility dashboard convention of stacked dark-navy cards with an edge-to-edge vertical spotlight stage built for friends sharing a room on their own iPhones. The opening screen behaves like a live vertical media feed: warm character-reactive light fills the entire viewport up behind the status bar and Dynamic Island, soft deterministic film grain warms the gradient field, an unboxed pure-white vertical icon rail floats along the trailing edge, and high-contrast thumb-zone room actions sit anchored over a smooth multi-stop dark scrim.

Scrolling transitions without hard chrome breaks into three visually distinct game registers held together by the obsidian void ground (`#0A0A0A`). Arcade Classics (`Wanted!`, `Timber!`, `Mathletics`) read as full-bleed theatrical posters with crisp white `Play` pills; Lumosity-style Brain Gym titles sit in a two-column grid of radial-washed obsidian tiles with bespoke geometric `Canvas` watermarks; and DS Brain Age classics break contrast intentionally onto warm ruled archival paper (`#F3EDE0`) with serif titles and vermilion hanko rating stamps (`#BE2626`).

Confirmed rejections: the retired `v1.0.37` cobalt-blue console tabletop shell, hard 3D offset keycap lips (`offset(y: 3)`/`lipColor` blocks), Rising-Sun / conic starburst ray motifs, uppercase eyebrow kickers above headings, gradient text fills, nested card stacks, and emoji glyphs standing in for icons.

**Key Characteristics:**
- Edge-to-edge obsidian void ground with warm sunlit amber-to-ember hero glow that cross-fades toward the active fighter (`Mario`, `Luigi`, `Peach`, `Yoshi`).
- Pure-white solid primary action surfaces paired with 1px white-bordered dark translucent secondary actions.
- Condensed heavy SF Pro display headings contrasted against regular warm off-white body copy and New York serif notebook titles for Brain Age.
- Static rasterized `Canvas` micro-grain (`StageFilmGrainOverlay`) and smooth multi-stop vertical + trailing-edge scrims instead of opaque box overlays.
- Strictly zero-bot local Wi-Fi identity surfaced in plain language across the top bar and hero headline.

## Colors

The palette balances deep theater obsidian neutrals against a sunlit amber-to-ember hero wash, crisp pure-white primary controls, semantic status accents, and warm archival sand paper reserved exclusively for DS Brain Age drills.

### Primary
- **Stage White** (`#F5F6F8`): Primary CTA fill (`Create a room`, poster `Play` pills, selected character chips), brand wordmark, hero headline, and floating monoline rail icons.
- **Stage Ink** (`#0A0A0C`): Primary dark ink placed exclusively on `Stage White` and `Accent Gold` surfaces (~19:1 contrast on `#F5F6F8`).
- **Stage Amber** (`#F59E0B`): Hero spotlight core warmth and amber highlight wash.
- **Stage Ember** (`#C2410C`): Lower warm transition stop grounding the hero stage before fading into obsidian void.
- **Mario Wash** (`#D97706`): Default top-of-stage warm sunlit stop when Mario is selected; shifts smoothly per character (`Luigi` `#B58918`/`#1A6B4A`, `Peach` `#E07A5F`/`#9E2A5B`, `Yoshi` `#CA8A04`/`#2D7A3F`).

### Secondary
- **Accent Gold** (`#FFBE2E`): Active update-available banner fill, notification highlight on the rail update icon, and `Wanted!` personal-best label text on dark scrims.
- **Accent Sky** (`#3EA8FF`): Multiplayer join-by-code control and `Mathletics` personal-best indicator.
- **Accent Mint** (`#2ED47A`): Live connected room status dot/border and `Timber!` personal-best indicator.
- **Accent Coral** (`#FF5252`): Update indicator badge dot (`8pt` circle ringed in black).

### Tertiary
- **Stamp Vermilion** (`#BE2626`): Hanko-style circular `Brain Age` score stamps, untimed 3-lives heart tags on archival paper (`5.15:1` contrast against `#F3EDE0`), and the `Rated 20–80` capsule tint.
- **Low to High Ochre** (`#92400E`): High-contrast dark amber ink and badge fill for `Low to High` on archival paper (`6.08:1` against `#F3EDE0`, `7.09:1` with white icon ink).

### Neutral
- **Void Obsidian** (`#0A0A0A`): Root viewport backdrop, below-fold canvas, and bottom hero scrim terminus.
- **Ink Surface** (`#121316`): Base fill for `Brain gym` tiles, the inline `Custom faces` hairline row, and secondary sheet backdrops.
- **Surface Raised** (`#1B1D22`): Default panel fill for modal sheets (`LobbyView`, `FaceStudioView`, `UpdateSheetView`).
- **Surface Elevated** (`#252830`): Raised secondary button fill inside sheets (`Cancel download`, camera button).
- **Surface Well** (`#0F1013`): Recessed wells for text inputs, summary callouts, and mascot previews inside sheets.
- **Slate Surface** (`#1E2026`): Translucent neutral step underlying secondary UI capsules.
- **Mist Glow** (`#2A2F39`): Whisper radial top wash in `ConsoleBackdropView` for modal sheets (`42%` opacity).
- **Fog Steel** (`#5A6472`): Cool structural mid-neutral token retained in `ArcadeTheme`.
- **Dusk Muted** (`#8B857E`): Tertiary warm metadata labels (`6 games`, colophon footer).
- **Text Secondary** (`#C2BCB4`): Warm-tinted secondary body copy across dark cards and descriptions. Never use cold flat neutral gray on warm dark surfaces.
- **Sand Parchment** (`#C7B9A6`): Warm neutral cue for `15 titles`, hairline row trailing `Add`/`Edit` controls, Brain Gym default skill labels, and archival card borders.
- **Paper Archival** (`#F3EDE0`): Ruled notebook stock exclusive to DS `Brain Age` cards (`paperRule` `#627D9E` at `18%`, `paperMargin` `#CE4A42` at `22%`).
- **Paper Ink** (`#16181D`): High-contrast serif title ink on `Paper Archival`.
- **Paper Muted** (`#52514E`): Secondary body and `60s` rule-tag ink on `Paper Archival`.

### Named Rules
**The Pure-White Primary Rule.** Reserve solid `Stage White` (`#F5F6F8`) strictly for the single dominant action in a group (`Create a room`, active character chip, poster `Play` pill, primary sheet action). Supporting actions stay hairline-bordered over dark translucent ground so hierarchy reads at arm's length across a dim room.

**The Scrim Before Chrome Rule.** When floating pure-white glyphs or captions over bright character washes, darken the underlying atmosphere with a smooth multi-stop vertical or trailing-edge scrim (`56%–64%` edge stop fading to clear) rather than wrapping every control in an opaque box. Every foreground label over a wash must clear WCAG AA (`4.5:1`).

**The Archival Paper Split Rule.** Reserve `Paper Archival` (`#F3EDE0`) and `Stamp Vermilion` (`#BE2626`) exclusively for the DS `Brain Age` collection and countdown/result backdrops matching those drills. Keep Arcade Classics and Brain Gym grounded in dark obsidian surfaces so the three collections separate visually at scroll speed.

## Typography

**Display Font:** SF Pro (`.fontWidth(.condensed)`, system default sans)
**Body Font:** SF Pro Text (system default sans)
**Editorial / Notebook Font:** New York (`.design(.serif)`) for DS `Brain Age` headings and card titles

**Character:** Tight, ultra-heavy condensed SF Pro gives party titles poster presence inside a 375–393pt phone column without inflating line height, paired with calm regular-weight warm off-white body copy and crisp New York serif for the tactile notebook section. Numeric counters, room codes, versions, and timers always use `.monospacedDigit()`.

### Hierarchy
- **Display** (`900` Black Condensed, `39px` standard / `32px` compact, `line-height: 0.96`, `-0.008em` tracking): Opening two-line hero statement (`Play together, no bots.`), scaled via `@ScaledMetric` (capped at `48px` / `42px`).
- **Poster Title** (`900` Black Condensed, `31–32px`, `line-height: 1.02`): Full-bleed Arcade spotlight titles (`WANTED!`, `TIMBER!`, `MATHLETICS`).
- **Brand** (`900` Black Condensed, `27px`, `+0.022em` tracking): Top-left `MINIGAMES` wordmark (`@ScaledMetric`, capped at `34px`).
- **Serif Heading** (`700` Bold Serif, `25px` section / `16px` card, `line-height: 1.12`): `Brain Age` section header and ruled card titles.
- **Section Heading** (`900` Black Condensed, `24px`, `line-height: 1.12`): `Brain gym` section title (`17px` condensed inside individual Brain Gym tiles).
- **Body** (`400` Regular, `13.5px` hero / `12.5px` compact / `11.5–13px` cards, `line-height: 1.35`): One-line game descriptions and hero subcopy (`@ScaledMetric` on hero subcopy).
- **Label** (`600` Semibold to `700` Bold, `11–12px`, `line-height: 1.15`): Right-rail action captions (`11px`, `minimumScaleFactor: 0.85`), rule tags (`60s`, `3` hearts), status pills (`2–8 local Wi-Fi`), and character chip names (`11.5px`).

### Named Rules
**The Zero-Eyebrow Rule.** Never stack small uppercase kicker or eyebrow labels above headings. Let condensed display titles and a single calm line of supporting body copy carry context directly.

**The Eleven-Point Floor Rule.** All readable UI labels (rail captions, rule capsules, chips, metadata) start at `11pt` or larger with `minimumScaleFactor >= 0.82` (only decorative `accessibilityHidden` stamp micro-glyphs like the `AGE` mark inside the `34×34pt` circular hanko ring sit smaller).

## Layout

Minigames is designed portrait-first for one-handed thumb operation across compact (`375×667` iPhone SE, `isCompact = safeHeight < 690`) and modern tall iPhones (`393×852` iPhone 16 Pro and larger).

- **Opening Stage (`fullBleedPartyStage`):** Fills `100%` of the safe vertical viewport (`647pt` SE / `759pt` 16 Pro) at standard Dynamic Type, switching to `minHeight: safeHeight` at Accessibility text sizes so copy never clips. `ScrollView` uses native iOS 17 `.scrollClipDisabled()` so the atmospheric backdrop extends behind the status bar and Dynamic Island without clipping while keeping interactive controls strictly inside safe-area bounds. A split top-wash / `Void Obsidian` overscroll fill sits behind `ScrollView`.
- **Stage Horizontal Padding:** `18pt` left and right (`stage-x`). Inside the middle band, `PartyConstellationStage` expands left-of-center (`maxWidth: .infinity`) beside a fixed `58pt` trailing action rail (`4pt` gap).
- **Below-Fold Library Deck:** `16pt` horizontal padding (`gutter`), `18pt` vertical gap between stacked posters and inline hairline row, `20pt` extra top breathing room before section headers (`Brain gym`, `Brain Age`), `12pt` row and column gap inside strict two-column grids (`HStack` pairs), and `40pt` bottom footer padding (`footer`).
- **Downward Scroll Order (Invariant):** `home.soloButton` (`Wanted!`) → `home.faceStudioButton` (`Custom faces`) → `home.timberSoloButton` (`Timber!`) → `home.mathleticsSoloButton` (`Mathletics`) → `home.lumosityHeader` + 6 Brain Gym tiles → `home.brainAgeHeader` + 6 Brain Age cards. This matches XCUITest's single-direction `scrollUntilHittable` contract.

## Elevation & Depth

Depth is achieved through soft ambient blurred shadows, translucent dark scrims, and subtle `1px` white hairline strokes (`12%–36%` opacity) — never hard offset 3D slabs. Resting panels stay tight to the obsidian canvas; shadows softly separate floating portraits, `Play` pills, and cards from glowing gradients.

### Shadow Vocabulary
- **Hero Portrait Float** (`0 12px 20px rgba(0, 0, 0, 0.46)`): Lifts the active selected character portrait in `PartyConstellationStage` above its orbiting friends.
- **Panel & Poster Lift** (`0 6px 14px rgba(0, 0, 0, 0.32)`): Default ambient shadow on `consolePanel` sheets and modal containers.
- **Button Primary Rest / Press** (`0 6px 12px rgba(0, 0, 0, 0.34)` → `0 2px 4px rgba(0, 0, 0, 0.18)`): Used by `StageActionButtonStyle.primaryWhite` with `scaleEffect(0.98)` over `0.14s easeOut`.
- **Tile Soft Lift** (`0 5px 10px rgba(0, 0, 0, 0.32)`): Grounds Brain Gym (`0.32`) and Brain Age (`0.28`) grid cards.
- **Rail Glyph Halo** (`0 2px 5px rgba(0, 0, 0, 0.65)` icon / `0 1px 4px rgba(0, 0, 0, 0.80)` caption): Tight dark drop shadow reinforcing legibility over the trailing scrim.

### Named Rules
**The Soft-Shadow Only Rule.** Hard unblurred offset fills (`offset(y: 3)` lip rectangles beneath buttons or cards) are forbidden. Legacy `TactileKeycapStyle` retains its initializer signature for compatibility across untouched minigames but renders solely as a soft blurred shadow plus hairline stroke.

## Shapes

Every rectangular container uses Apple's continuous squircle corner curve (`style: .continuous`) rather than circular arcs, stepping up in radius as surface area grows:

- **Small icon badge (`8pt`):** `Brain Age` `28×28pt` colored category icon tile inside notebook cards.
- **Inline controls & pills (`12–13pt`):** Poster `Play` pill (`12pt`), conditional update/room banners (`12pt`), primary `Create a room` and secondary `Join room` buttons (`13pt`).
- **Inline hairline row (`15pt`):** `Custom faces` horizontal action row (`58pt` tall).
- **Two-column cards (`16–17pt`):** `Brain Age` notebook cards (`16pt`) and `Brain gym` obsidian tiles (`17pt`).
- **Full-bleed spotlight posters (`20pt`):** `Wanted!` (`236pt` tall), `Timber!` (`186pt` tall), and `Mathletics` (`186pt` tall), framed with a `1pt` `white @ 14%` inner stroke.
- **Capsules (`9999pt`):** Status badge (`2–8 local Wi-Fi`), character selector chips (`44pt` tall), and rule tags (`Timed`, `30s`, `60s`, `3` hearts).
- **Circles:** Hero and satellite portraits ringed in white (`3.2pt` hero, `1.8–2.0pt` satellites), concentric orbital stage rings (`1pt` hairline at `20% / 11% / 6%` opacity), and tilted (`-8°`) `34×34pt` `Brain Age` hanko stamps.

## Components

Every interactive control satisfies a minimum `44×44pt` touch target and responds with quiet physical compression (`0.976–0.982` scale, `0.14s easeOut`), disabled automatically under `-UITEST_QUIESCE` and `accessibilityReduceMotion`.

### Buttons
Crisp, high-contrast rectangular pills with `13pt` continuous corners (`StageActionButtonStyle`).
- **Shape:** Gently rounded squircle (`13pt` radius; `12pt` on poster `Play` pills and banners).
- **Primary (`primaryWhite`):** Solid `Stage White` (`#F5F6F8`), `Stage Ink` (`#0A0A0C`) bold label (`15.5pt`), `1pt` `white @ 60%` hairline border, `52pt` height (`48pt` compact). Pressed: `88%` opacity, `0.98` scale, tightened shadow.
- **Secondary (`secondaryBordered`):** Translucent charcoal (`#16181D` at `72%`, `92%` pressed), `Stage White` semibold label (`15.5pt`), `1.1pt` `white @ 36%` hairline stroke (`65%` pressed), `52pt` height (`48pt` compact).
- **Tinted Banner (`tintedAccent`):** Solid `Accent Gold` (`#FFBE2E`) with `Stage Ink` text and inverted dark `Update` capsule (`minHeight: 44pt`) when a new GitHub release is available.

### Chips
Equal-width horizontal fighter pills anchored immediately above room actions (`7pt` gap).
- **Style:** Full capsule (`9999pt`), `minHeight: 44pt`, `21×21pt` circular portrait + `11.5pt` character name (`Mario`, `Luigi`, `Peach`, `Yoshi`).
- **Unselected:** `white @ 11%` fill, `white @ 24%` `1pt` stroke, `Stage White` semibold text.
- **Selected:** Solid `Stage White` (`#F5F6F8`) fill, solid white stroke, `Stage Ink` bold text, character-colored ring around mini portrait. Tapping triggers a `.spring(response: 0.34, dampingFraction: 0.74)` swap in `PartyConstellationStage` and cross-fades the ambient hero glow (`0.42s easeOut`).

### Cards / Containers
Three tiered card families stacked below the fold without nested cards.
- **Arcade Spotlight Poster:** Entire poster is a single `Button` (`CartridgePressStyle(depth: 1.5)`) — never `.onTapGesture` over a nested `Button`. Layers a bespoke `Canvas` scene + `StageFilmGrainOverlay`, top-right translucent rule capsule, bottom dark multi-stop scrim, lower-left condensed title + 1-line subtitle (`minimumScaleFactor: 0.84`), and lower-right non-interactive `posterPlayPill` visual chrome.
- **Brain Gym Tile:** `152pt` tall, `17pt` radius, `Ink Surface` (`#121316`) base with upper-right radial jewel glow (`primaryHex @ 34%`), `78×78pt` geometric `BrainGymWatermark` `Canvas`, subtle bottom darkening gradient, white monoline SF Symbol top-left, rule capsule top-right, condensed title, 2-line subtitle, and bottom skill/best-score row with `arrow.up.right`.
- **Brain Age Notebook Card:** `150pt` tall, `16pt` radius, ruled `Paper Archival` (`#F3EDE0`) with vertical margin rule (`x = 11pt`), `18pt` leading content padding, `28×28pt` colored icon square (`secondaryHex`), top-right rule capsule or tilted `-8°` `Stamp Vermilion` circular `AGE` hanko stamp (`accessibilityHidden(true)` because best age is folded into the button's `accessibilityLabel`), New York serif title, 2-line description, and circular `24×24pt` play indicator.
- **Inline Hairline Row (`Custom faces`):** `58pt` minimum height, `15pt` radius, `Ink Surface` fill, `1pt` `white @ 12%` stroke, overlapping `-10pt` circular face stack, two-line caption, and trailing `Sand Parchment` `Add`/`Edit` chevron.

### Floating Right Action Rail (Signature Component)
Unboxed vertical column of 4 pure-white monoline SF Symbols (`58pt` rail width, `56×52pt` standard / `56×46pt` compact hit target per action, `14pt` / `6pt` spacing) pinned to the right edge over a smooth trailing dark scrim (`64%` edge stop, `44%` mid stop):
1. `speaker.wave.2` / `speaker.slash` (`Sound` / `Muted`, `home.soundButton`)
2. `face.smiling` (`N faces`, `home.railFacesButton`)
3. `arrow.down.circle` / `.fill` (`v1.0.x`, gold tint + `Accent Coral` dot when update ready, `home.updateButton`)
4. `play.circle` (`Wanted`, `home.railQuickPlayButton`)

### Party Constellation Stage (Signature Component)
Non-interactive (`allowsHitTesting(false)`) orbital showcase filling the hero center-left band. Static concentric hairline rings sit outside the `TimelineView`; 4 drifting bokeh motes, 3 orbiting unselected character portraits, 1 custom `Wanted!` face (or `gamecontroller.fill` + `15` emblem when no custom faces are enabled), and the active spotlight character (`88pt` compact / `114pt` standard) update gently at `30fps` (`minimumInterval: 1.0 / 30.0`) and freeze completely when `-UITEST_QUIESCE` or `accessibilityReduceMotion` is active.

### Inputs / Fields
Used in modal `LobbyView` for 4-letter room code entry: `Surface Well` (`#0F1013`) fill, `13pt` continuous radius, `1pt` `white @ 14%` hairline border, `17pt` monospaced black uppercase text with `2pt` tracking.

### Navigation
`NavigationStack` hides the default iOS bar on `HomeView` (`.toolbar(.hidden, for: .navigationBar)`) in favor of `heroTopBar` (`MINIGAMES` left, `2–8 local Wi-Fi` or live `Room XXXX` capsule right). Secondary workflows (`LobbyView`, `FaceStudioView`, `UpdateSheetView`) open as dark modal sheets (`.preferredColorScheme(.dark)`) with standard inline navigation titles and trailing `Done` / close controls; all 15 games launch via `.fullScreenCover`.

## Do's and Don'ts

### Do:
- **Do** keep `Create a room`, `Join room`, all 4 character chips, `heroTopBar`, right rail actions, and the `Solo games` cue inside the initial un-scrolled viewport at both `375×667` (iPhone SE) and `393×852` (iPhone 16 Pro) with zero overlapping frames.
- **Do** bleed the hero gradient behind the top safe area using `.scrollClipDisabled()` paired with a matching top overscroll wash so no flat `#0A0A0A` bar appears behind the Dynamic Island.
- **Do** wrap each tappable poster card in a single `Button` (`CartridgePressStyle`) so VoiceOver exposes one clean action and press feedback covers the whole card.
- **Do** gate every `TimelineView`, spring transition, and ambient glow cross-fade on `isUITestQuiesce || reduceMotion`, and rasterize static procedural grain via `.drawingGroup()`.
- **Do** preserve warm off-white text (`#F5F6F8`, `#C2BCB4`, `#8B857E`) over dark surfaces and verify `>= 4.5:1` WCAG AA contrast for every accent ink placed on `#F3EDE0` archival paper (`>= 5.15:1` shipped).
- **Do** maintain exact downward-only scroll order and every existing `accessibilityIdentifier` required by `MinigamesUITests`.

### Don't:
- **Don't** add uppercase eyebrow/kicker labels above headlines, gradient text fills, or one-sided decorative accent bars on cards.
- **Don't** use hard unblurred 3D offset shadows or solid lip rectangles (`offset(y: 3)`) behind buttons or cards.
- **Don't** draw Rising-Sun or conic starburst ray wedges behind characters or posters; use layered radial spotlights, hairline orbital rings, and soft bokeh motes instead.
- **Don't** use emoji characters or generic AI-cliché glyphs (`sparkles`) as UI icons; choose literal monoline SF Symbols (`gamecontroller.fill`, `wifi`, `face.smiling`, `speaker.wave.2`).
- **Don't** nest interactive `Button` elements inside an outer `.onTapGesture` container.
- **Don't** drop readable UI text below `11pt` or ship interactive touch targets shorter than `44pt`.
- **Don't** copy direction-contract notes, seed identifiers, or design-brief headings into Swift comments or player-facing strings.

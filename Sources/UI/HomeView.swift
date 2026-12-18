import SwiftUI

/// Main Minigames launch screen designed as a full-bleed vertical party stage.
/// First viewport gives the whole screen to the sunlit character spotlight, a floating pure-white
/// right action rail, and thumb-zone multiplayer room actions; scrolling transitions smoothly into
/// full-bleed Arcade spotlight posters, Brain Gym tiles, and warm archival paper Brain Age cards.
public struct HomeView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var faceStore: FaceStore
    private let updater: GitHubUpdater
    @ObservedObject var p2p: P2PMultiplayerSession

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase

    @Namespace private var characterChipNamespace

    @ScaledMetric(relativeTo: .largeTitle) private var brandTitleSize: CGFloat = 27
    @ScaledMetric(relativeTo: .largeTitle) private var heroHeadlineSize: CGFloat = 39
    @ScaledMetric(relativeTo: .title) private var heroHeadlineCompactSize: CGFloat = 32
    @ScaledMetric(relativeTo: .subheadline) private var heroSubcopySize: CGFloat = 13.5
    @ScaledMetric(relativeTo: .subheadline) private var heroSubcopyCompactSize: CGFloat = 12.5

    @State private var showFaceStudio = false
    @State private var showUpdater = false
    @State private var soundOn = true
    @State private var hasUpdateBanner = false
    @State private var liveDotPulse = false

    public init(
        appState: AppState,
        faceStore: FaceStore,
        updater: GitHubUpdater,
        p2p: P2PMultiplayerSession
    ) {
        self.appState = appState
        self.faceStore = faceStore
        self.updater = updater
        self.p2p = p2p
    }

    private var isMotionPaused: Bool {
        ArcadeTheme.isUITestQuiesce || reduceMotion
    }

    private var isHomeOccluded: Bool {
        scenePhase != .active || appState.activeGame != nil || showFaceStudio || showUpdater || appState.isShowingLobby || appState.setupGame != nil
    }

    private var isRegularWidth: Bool {
        horizontalSizeClass == .regular
    }

    private var readableMaxWidth: CGFloat {
        isRegularWidth ? 760 : .infinity
    }

    private var hasActiveRoom: Bool {
        p2p.role != .idle && !p2p.roomCode.isEmpty
    }

    private var totalGameCount: Int {
        MinigameCatalog.all.count
    }

    public var body: some View {
        NavigationStack {
            GeometryReader { viewport in
                let safeHeight = max(560, viewport.size.height)
                let viewportWidth = max(320, viewport.size.width)
                let topBleed = viewport.safeAreaInsets.top
                let isCompact = safeHeight < 690
                let topWash = stageAtmosphere(for: p2p.localCharacter).top

                ZStack {
                    VStack(spacing: 0) {
                        topWash
                            .frame(height: safeHeight * 0.35 + topBleed)
                        ArcadeTheme.void
                    }
                    .ignoresSafeArea()
                    .animation(isMotionPaused ? nil : .easeOut(duration: 0.42), value: p2p.localCharacter)

                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            // Opening full-bleed multiplayer party stage
                            fullBleedPartyStage(
                                safeHeight: safeHeight,
                                viewportWidth: viewportWidth,
                                topBleed: topBleed,
                                isCompact: isCompact
                            )

                            // BELOW THE FOLD: Vertical poster feed & 18-game library (strict downward scroll invariant)
                            VStack(alignment: .leading, spacing: 18) {
                                wantedSpotlightPoster

                                customFacesHairlineRow

                                timberSpotlightPoster

                                colorDropSpotlightPoster

                                mathleticsSpotlightPoster

                                overloadSpotlightPoster

                                starSnatchSpotlightPoster

                                HomeBrainLibrarySectionsView(
                                    brainSession: appState.brainSession,
                                    isRegularWidth: isRegularWidth,
                                    onLaunch: { id in
                                        appState.openGameSetup(for: id)
                                    }
                                )

                                colophonFooter
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 16)
                            .padding(.bottom, 40)
                            .frame(maxWidth: readableMaxWidth, alignment: .leading)
                            .frame(maxWidth: .infinity)
                            .background(ArcadeTheme.void)
                        }
                    }
                    .scrollClipDisabled()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showFaceStudio) {
                FaceStudioView(faceStore: faceStore)
            }
            .sheet(isPresented: $appState.isShowingLobby, onDismiss: {
                appState.handleLobbySheetDismissed()
            }) {
                LobbyView(appState: appState, p2p: p2p, faceStore: faceStore)
            }
            .sheet(isPresented: $showUpdater) {
                UpdateSheetView(updater: updater)
            }
            .sheet(item: $appState.setupGame, onDismiss: {
                appState.handleSetupSheetDismissed()
            }) { game in
                GameSetupSheetView(appState: appState, gameId: game)
            }
        }
        .fullScreenCover(item: $appState.activeGame, onDismiss: {
            appState.handleGameCoverDismissed()
        }) { game in
            switch game {
            case .wanted:
                WantedGameView(viewModel: appState.wantedViewModel) {
                    appState.dismissGame()
                }
            case .timber:
                TimberGameView(viewModel: appState.timberViewModel) {
                    appState.dismissGame()
                }
            case .colorDrop:
                ColorDropGameView(viewModel: appState.colorDropViewModel) {
                    appState.dismissGame()
                }
            case .mathletics:
                MathleticsGameView(viewModel: appState.mathleticsViewModel) {
                    appState.dismissGame()
                }
            case .overload:
                OverloadGameView(viewModel: appState.overloadViewModel) {
                    appState.dismissGame()
                }
            case .starSnatch:
                StarSnatchGameView(viewModel: appState.starSnatchViewModel) {
                    appState.dismissGame()
                }
            case .speedMatch, .memoryMatrix, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow, .echoPulse,
                 .lowToHigh, .headCount, .triangleMath, .connectMaze, .numberCruncher, .timeLapse:
                BrainGameHostView(session: appState.brainSession) {
                    appState.dismissGame()
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            soundOn = ArcadeFeedback.shared.soundEnabled
            hasUpdateBanner = updater.isUpdateAvailable
            syncLiveDotPulse()
        }
        .onChange(of: hasActiveRoom) { _, _ in
            syncLiveDotPulse()
        }
        .onChange(of: isHomeOccluded) { _, _ in
            syncLiveDotPulse()
        }
    }

    private func syncLiveDotPulse() {
        guard hasActiveRoom, !isMotionPaused, !isHomeOccluded else {
            liveDotPulse = false
            return
        }
        withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
            liveDotPulse = true
        }
    }

    // MARK: - First Viewport: Full-Bleed Party Stage

    private func fullBleedPartyStage(
        safeHeight: CGFloat,
        viewportWidth: CGFloat,
        topBleed: CGFloat,
        isCompact: Bool
    ) -> some View {
        let accent = stageAtmosphere(for: p2p.localCharacter)
        let spotlightRadius = max(270, viewportWidth * 0.44)
        let secondaryRadius = max(210, viewportWidth * 0.34)
        let allowStageGrowth = dynamicTypeSize.isAccessibilitySize
            || (dynamicTypeSize >= .xxxLarge && (hasUpdateBanner || hasActiveRoom))
        let extraFaces = Array(faceStore.customFaces.filter(\.isEnabled).prefix(2)).map { faceStore.image(for: $0) }

        return ZStack(alignment: .top) {
            // Full-bleed atmospheric backdrop bleeding behind Dynamic Island / status bar
            ZStack {
                ZStack {
                    LinearGradient(
                        colors: [accent.top, accent.mid, accent.low, ArcadeTheme.void],
                        startPoint: UnitPoint(x: 0.42, y: 0.0),
                        endPoint: UnitPoint(x: 0.50, y: 0.96)
                    )

                    RadialGradient(
                        colors: [
                            accent.spotlight.opacity(0.72),
                            accent.mid.opacity(0.24),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.42, y: 0.34),
                        startRadius: 12,
                        endRadius: spotlightRadius
                    )

                    RadialGradient(
                        colors: [
                            p2p.localCharacter.primaryColor.opacity(0.28),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.22, y: 0.22),
                        startRadius: 8,
                        endRadius: secondaryRadius
                    )
                }
                .animation(isMotionPaused ? nil : .easeOut(duration: 0.42), value: p2p.localCharacter)

                StageFilmGrainOverlay(opacity: 0.044)

                // Soft top + deep bottom multi-stop scrim guaranteeing crisp text contrast
                LinearGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.56), location: 0.0),
                        .init(color: Color.black.opacity(0.24), location: 0.15),
                        .init(color: Color.clear, location: 0.40),
                        .init(color: Color.black.opacity(0.58), location: 0.62),
                        .init(color: Color.black.opacity(0.90), location: 0.80),
                        .init(color: ArcadeTheme.void, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // Smooth trailing-edge scrim so the unboxed pure-white rail clears WCAG AA on every character wash
                LinearGradient(
                    stops: [
                        .init(color: Color.clear, location: 0.56),
                        .init(color: Color.black.opacity(0.44), location: 0.76),
                        .init(color: Color.black.opacity(0.64), location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
            .frame(height: safeHeight + topBleed)
            .offset(y: -topBleed)
            .allowsHitTesting(false)

            // Safe-area foreground composition filling exact visible viewport height
            VStack(alignment: .leading, spacing: 0) {
                heroTopBar
                    .padding(.top, isCompact ? 8 : 12)

                #if !APP_STORE_BUILD
                HomeUpdateBannerSlot(
                    updater: updater,
                    showUpdater: $showUpdater,
                    isVisible: $hasUpdateBanner
                )
                #endif

                if hasActiveRoom {
                    activeRoomBanner
                        .padding(.top, 8)
                }

                // Middle stage: orbiting character constellation + pure-white floating right action rail
                HStack(alignment: .center, spacing: 0) {
                    PartyConstellationStage(
                        selected: p2p.localCharacter,
                        extraFaces: extraFaces,
                        totalGameCount: totalGameCount,
                        isCompact: isCompact,
                        isMotionPaused: isMotionPaused || isHomeOccluded,
                        allowTransitionMotion: !isMotionPaused
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                    floatingRightActionRail(isCompact: isCompact)
                        .padding(.leading, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, isCompact ? 4 : 8)

                // Bottom thumb-zone overlay over smooth dark scrim
                bottomThumbZone(isCompact: isCompact)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, isCompact ? 6 : 12)
            .frame(maxWidth: readableMaxWidth, alignment: .leading)
            .frame(
                minHeight: safeHeight,
                maxHeight: allowStageGrowth ? .infinity : safeHeight,
                alignment: .top
            )
            .frame(maxWidth: .infinity)
        }
        .frame(
            minHeight: safeHeight,
            maxHeight: allowStageGrowth ? .infinity : safeHeight
        )
    }

    private func stageAtmosphere(for character: PlayableCharacter) -> (top: Color, mid: Color, low: Color, spotlight: Color) {
        switch character {
        case .mario:
            return (Color(hex: 0xD97706), Color(hex: 0xB83B0E), Color(hex: 0x260D06), Color(hex: 0xFFD25A))
        case .luigi:
            return (Color(hex: 0xB58918), Color(hex: 0x1A6B4A), Color(hex: 0x092117), Color(hex: 0xF5D461))
        case .peach:
            return (Color(hex: 0xE07A5F), Color(hex: 0x9E2A5B), Color(hex: 0x240B16), Color(hex: 0xFFD6A5))
        case .yoshi:
            return (Color(hex: 0xCA8A04), Color(hex: 0x2D7A3F), Color(hex: 0x0C2111), Color(hex: 0xFDE047))
        }
    }

    private var heroTopBar: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Text("MINIGAMES")
                    .font(.system(size: min(brandTitleSize, 34), weight: .black))
                    .fontWidth(.condensed)
                    .tracking(0.6)
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .shadow(color: Color.black.opacity(0.38), radius: 6, y: 2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityLabel("Minigames, local multiplayer party games")
            .accessibilityIdentifier("home.titleBlock")

            Spacer(minLength: 8)

            if hasActiveRoom {
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    appState.openActiveRoom()
                } label: {
                    statusCapsuleContent(isLive: true)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Return to room \(p2p.roomCode)")
            } else {
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    appState.openCreateRoom()
                } label: {
                    statusCapsuleContent(isLive: false)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open multiplayer lobby, 2 to 8 local Wi-Fi")
            }
        }
    }

    private func statusCapsuleContent(isLive: Bool) -> some View {
        HStack(spacing: 6) {
            ZStack {
                if isLive && !isMotionPaused {
                    Circle()
                        .fill(ArcadeTheme.mint.opacity(liveDotPulse ? 0.16 : 0.45))
                        .frame(width: liveDotPulse ? 12 : 7, height: liveDotPulse ? 12 : 7)
                }
                Circle()
                    .fill(isLive ? ArcadeTheme.mint : ArcadeTheme.stageWhite.opacity(0.88))
                    .frame(width: 6, height: 6)
            }
            .frame(width: 10, height: 10)

            Text(isLive ? "Room \(p2p.roomCode)" : "2–8 local Wi-Fi")
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ArcadeTheme.stageWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(Color.black.opacity(isLive ? 0.50 : 0.38), in: Capsule())
        .overlay(
            Capsule().strokeBorder(
                isLive ? ArcadeTheme.mint.opacity(0.55) : Color.white.opacity(0.24),
                lineWidth: 1
            )
        )
    }

    /// Signature pure-white monoline floating action rail anchored on the right edge.
    private func floatingRightActionRail(isCompact: Bool) -> some View {
        let spacing: CGFloat = isCompact ? 6 : 14

        return VStack(spacing: spacing) {
            HomeRailActionButton(
                systemImage: soundOn ? "speaker.wave.2" : "speaker.slash",
                label: soundOn ? "Sound" : "Muted",
                accessibilityLabel: soundOn ? "Mute sound" : "Unmute sound",
                showBadgeDot: false,
                isCompact: isCompact,
                id: "home.soundButton"
            ) {
                soundOn.toggle()
                ArcadeFeedback.shared.soundEnabled = soundOn
                if soundOn { ArcadeFeedback.shared.playButtonTap() }
            }

            HomeRailActionButton(
                systemImage: "face.smiling",
                label: "\(faceStore.activeLocalDeck.count) faces",
                accessibilityLabel: "Open Face Studio, \(faceStore.activeLocalDeck.count) faces active",
                showBadgeDot: false,
                isCompact: isCompact,
                id: "home.railFacesButton"
            ) {
                ArcadeFeedback.shared.playButtonTap()
                showFaceStudio = true
            }

            HomeUpdateRailButton(
                updater: updater,
                isCompact: isCompact,
                onTap: {
                    ArcadeFeedback.shared.playButtonTap()
                    showUpdater = true
                }
            )

            HomeRailActionButton(
                systemImage: "play.circle",
                label: "Wanted",
                accessibilityLabel: "Quick play Wanted solo",
                showBadgeDot: false,
                isCompact: isCompact,
                id: "home.railQuickPlayButton"
            ) {
                ArcadeFeedback.shared.playButtonTap()
                appState.openGameSetup(for: .wanted)
            }
        }
        .frame(width: 58)
    }

    private func bottomThumbZone(isCompact: Bool) -> some View {
        VStack(alignment: .leading, spacing: isCompact ? 9 : 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Play together,\nno bots.")
                    .font(.system(size: isCompact ? min(heroHeadlineCompactSize, 42) : min(heroHeadlineSize, 48), weight: .black))
                    .fontWidth(.condensed)
                    .tracking(-0.3)
                    .lineSpacing(-2)
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .fixedSize(horizontal: false, vertical: true)

                Text("\(totalGameCount) synced party and brain games on one room code.")
                    .font(.system(size: isCompact ? min(heroSubcopyCompactSize, 17) : min(heroSubcopySize, 18), weight: .regular))
                    .foregroundStyle(Color(hex: 0xE5DDD2))
                    .lineLimit(2)
            }

            // 4 horizontal 44pt character chips with matched-geometry pure-white pill glide
            HStack(spacing: 7) {
                ForEach(PlayableCharacter.allCases) { character in
                    let isSelected = (character == p2p.localCharacter)
                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        if isMotionPaused {
                            p2p.localCharacter = character
                        } else {
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.74)) {
                                p2p.localCharacter = character
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(uiImage: CharacterPortraitCache.portrait(for: character))
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(width: 21, height: 21)
                                .background(character.primaryColor.opacity(isSelected ? 0.25 : 0.35), in: Circle())
                                .overlay(
                                    Circle().stroke(
                                        isSelected ? character.primaryColor : Color.white.opacity(0.30),
                                        lineWidth: 1.2
                                    )
                                )
                                .accessibilityHidden(true)
                            Text(character.displayName)
                                .font(.system(size: 11.5, weight: isSelected ? .bold : .semibold))
                                .foregroundStyle(isSelected ? ArcadeTheme.stageInk : ArcadeTheme.stageWhite)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 4)
                        .background {
                            if isSelected {
                                if isMotionPaused {
                                    Capsule()
                                        .fill(ArcadeTheme.stageWhite)
                                } else {
                                    Capsule()
                                        .fill(ArcadeTheme.stageWhite)
                                        .matchedGeometryEffect(id: "home.activeCharacterChip", in: characterChipNamespace)
                                }
                            } else {
                                Capsule()
                                    .fill(Color.white.opacity(0.11))
                            }
                        }
                        .overlay(
                            Capsule().strokeBorder(
                                isSelected ? Color.white : Color.white.opacity(0.24),
                                lineWidth: 1
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play as \(character.displayName)")
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    .accessibilityIdentifier("character.\(character.rawValue)")
                }
            }
            .sensoryFeedback(.selection, trigger: p2p.localCharacter) { _, _ in
                !ArcadeTheme.isUITestQuiesce
            }

            // Primary pure-white & secondary hairline-bordered thumb-zone actions
            HStack(spacing: 10) {
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    appState.openCreateRoom()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .bold))
                        Text("Host lobby")
                            .font(.system(size: 15.5, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                    }
                    .foregroundStyle(ArcadeTheme.stageInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: isCompact ? 48 : 52)
                }
                .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 13))
                .layoutPriority(1.2)
                .accessibilityIdentifier("home.createRoomButton")

                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    appState.openJoinRoom()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "person.badge.plus")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("Join lobby")
                            .font(.system(size: 15.5, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                    }
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .frame(maxWidth: .infinity)
                    .frame(height: isCompact ? 48 : 52)
                }
                .buttonStyle(StageActionButtonStyle(variant: .secondaryBordered, cornerRadius: 13))
                .accessibilityIdentifier("home.joinRoomButton")
            }

            // Bottom scroll cue anchoring the start of the 18-game vertical deck
            VStack(spacing: 0) {
                Rectangle()
                    .fill(Color.white.opacity(0.14))
                    .frame(height: 1)

                HStack {
                    Text("Solo games")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(ArcadeTheme.stageWhite)
                    Spacer()
                    HStack(spacing: 5) {
                        Text("\(totalGameCount) titles")
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(ArcadeTheme.sand)
                }
                .padding(.top, isCompact ? 8 : 10)
                .padding(.bottom, 2)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("home.playSoloHeader")
        }
    }

    private var activeRoomBanner: some View {
        Button {
            ArcadeFeedback.shared.playButtonTap()
            appState.openActiveRoom()
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(ArcadeTheme.mint)
                    .frame(width: 8, height: 8)
                Text("Return to room \(p2p.roomCode) (\(p2p.players.count) connected)")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .truncationMode(.tail)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ArcadeTheme.mint)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(ArcadeTheme.mint.opacity(0.55), lineWidth: 1)
            )
        }
        .buttonStyle(CartridgePressStyle(depth: 1))
        .accessibilityIdentifier("home.activeRoomBanner")
    }

    // MARK: - Below-Fold Full-Bleed Arcade Spotlight Posters

    private var wantedSpotlightPoster: some View {
        let best = appState.wantedViewModel.soloHighScore
        let previewFaces = Array(faceStore.activeLocalDeck.prefix(5))
        let paused = isMotionPaused

        return Button {
            ArcadeFeedback.shared.playButtonTap()
            appState.openGameSetup(for: .wanted)
        } label: {
            ZStack(alignment: .bottom) {
                WantedSpotlightBackdrop()

                VStack {
                    HStack {
                        Spacer()
                        posterRuleBadge("Timed")
                    }
                    .padding(.top, 14)
                    .padding(.horizontal, 16)

                    Spacer(minLength: 4)

                    HStack(spacing: 9) {
                        ForEach(Array(previewFaces.enumerated()), id: \.element.id) { idx, face in
                            let isCenter = (idx == previewFaces.count / 2)
                            let dim: CGFloat = isCenter ? 60 : 44
                            Image(uiImage: faceStore.image(for: face))
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(width: dim, height: dim)
                                .padding(isCenter ? 4 : 3)
                                .background(Color.black.opacity(0.82), in: Circle())
                                .overlay(
                                    Circle().stroke(
                                        isCenter ? ArcadeTheme.stageWhite : Color.white.opacity(0.32),
                                        lineWidth: isCenter ? 2.5 : 1.2
                                    )
                                )
                                .shadow(color: Color.black.opacity(0.45), radius: isCenter ? 12 : 6, y: 5)
                                .offset(y: isCenter ? -6 : (idx % 2 == 0 ? 4 : -1))
                        }
                    }
                    .padding(.bottom, 76)
                }
                .allowsHitTesting(false)

                posterBottomScrim

                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("WANTED!")
                            .font(.system(size: 32, weight: .black))
                            .fontWidth(.condensed)
                            .foregroundStyle(ArcadeTheme.stageWhite)
                            .lineLimit(1)
                        Text(best > 0 ? "Best score \(best)" : "Spot the target face in the crowd")
                            .font(.system(size: 13, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(best > 0 ? ArcadeTheme.gold : Color(hex: 0xDDD6CC))
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                    }

                    Spacer(minLength: 4)

                    posterPlayPill
                }
                .padding(16)
            }
            .frame(height: 236)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(CartridgePressStyle(depth: 1.5))
        .scrollTransition(.interactive, axis: .vertical) { content, phase in
            content
                .scaleEffect(paused || phase.isIdentity ? 1.0 : 0.985)
                .offset(y: paused ? 0 : phase.value * 8)
        }
        .accessibilityLabel("Play Wanted solo\(best > 0 ? ", best score \(best)" : "")")
        .accessibilityIdentifier("home.soloButton")
    }

    /// Clean hairline inline row anchored right below Wanted! for custom friend faces.
    private var customFacesHairlineRow: some View {
        let customCount = faceStore.customFaces.filter(\.isEnabled).count
        let miniFaces = Array(faceStore.activeLocalDeck.prefix(3))
        let subtitle = customCount >= 2
            ? "\(customCount) custom faces active in Wanted!"
            : "Add photos of friends or pets to Wanted!"

        return Button {
            ArcadeFeedback.shared.playButtonTap()
            showFaceStudio = true
        } label: {
            HStack(spacing: 12) {
                HStack(spacing: -10) {
                    ForEach(miniFaces) { face in
                        Image(uiImage: faceStore.image(for: face))
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 30, height: 30)
                            .padding(2)
                            .background(ArcadeTheme.void, in: Circle())
                            .overlay(Circle().stroke(ArcadeTheme.ink, lineWidth: 2))
                    }
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Custom faces")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(ArcadeTheme.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Text(customCount >= 2 ? "Edit" : "Add")
                        .font(.system(size: 12.5, weight: .semibold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(ArcadeTheme.sand)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 58)
            .background(ArcadeTheme.ink, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
        }
        .buttonStyle(CartridgePressStyle(depth: 1))
        .accessibilityLabel("Custom faces. \(subtitle)")
        .accessibilityIdentifier("home.faceStudioButton")
    }

    private var timberSpotlightPoster: some View {
        let best = appState.timberViewModel.soloBestChops
        return arcadePoster(
            title: "TIMBER!",
            leadingCoopBadge: false,
            ruleTag: "30s",
            subtitle: best > 0 ? "Best \(best) chops" : "Chop opposite every branch",
            subtitleColor: best > 0 ? ArcadeTheme.mint : Color(hex: 0xC9DDD2),
            buttonId: "home.timberSoloButton",
            accessibilityLabel: "Play Timber solo\(best > 0 ? ", best \(best) chops" : "")",
            onPlay: { appState.openGameSetup(for: .timber) },
            backdrop: { TimberSpotlightBackdrop() }
        )
    }

    private var colorDropSpotlightPoster: some View {
        let best = appState.colorDropViewModel.soloBestCleared
        return arcadePoster(
            title: "COLOR DROP!",
            leadingCoopBadge: false,
            ruleTag: "Race",
            subtitle: best > 0 ? "Best \(best) cleared" : "Clear the falling color chain",
            subtitleColor: best > 0 ? Color(hex: 0x67E8F9) : Color(hex: 0xF5CAD4),
            buttonId: "home.colorDropSoloButton",
            accessibilityLabel: "Play Color Drop solo\(best > 0 ? ", best \(best) cleared" : "")",
            onPlay: { appState.openGameSetup(for: .colorDrop) },
            backdrop: { ColorDropSpotlightBackdrop() }
        )
    }

    private var mathleticsSpotlightPoster: some View {
        let best = appState.mathleticsViewModel.soloBestScore
        return arcadePoster(
            title: "MATHLETICS",
            leadingCoopBadge: false,
            ruleTag: "60s",
            subtitle: best > 0 ? "Best \(best) solved" : "Rapid mental arithmetic race",
            subtitleColor: best > 0 ? ArcadeTheme.sky : Color(hex: 0xCAD8EC),
            buttonId: "home.mathleticsSoloButton",
            accessibilityLabel: "Play Mathletics solo\(best > 0 ? ", best \(best) solved" : "")",
            onPlay: { appState.openGameSetup(for: .mathletics) },
            backdrop: { MathleticsSpotlightBackdrop() }
        )
    }

    private var overloadSpotlightPoster: some View {
        let best = appState.overloadViewModel.soloBestScore
        let bestSector = appState.overloadViewModel.soloBestSector
        let subtitle: String
        if best > 0 {
            subtitle = "Best \(best) · Sector \(max(1, bestSector))"
        } else {
            subtitle = "Shout fast, save the core"
        }
        return arcadePoster(
            title: "OVERLOAD!",
            leadingCoopBadge: true,
            ruleTag: "3 shields",
            subtitle: subtitle,
            subtitleColor: best > 0 ? Color(hex: 0xFDA4AF) : Color(hex: 0xF0CFD5),
            buttonId: "home.overloadSoloButton",
            accessibilityLabel: "Play Overload co-op or solo\(best > 0 ? ", best score \(best), sector \(max(1, bestSector))" : "")",
            onPlay: { appState.openGameSetup(for: .overload) },
            backdrop: { OverloadSpotlightBackdrop() }
        )
    }

    private var starSnatchSpotlightPoster: some View {
        let bestMs = appState.starSnatchViewModel.soloBestReactionMs
        let subtitle = bestMs.map { "Best \($0) ms reaction" } ?? "Hold steady, snatch on the bell"
        return arcadePoster(
            title: "STAR SNATCH!",
            leadingCoopBadge: false,
            ruleTag: "Duel",
            subtitle: subtitle,
            subtitleColor: bestMs != nil ? ArcadeTheme.gold : Color(hex: 0xDAD2EC),
            buttonId: "home.starSnatchSoloButton",
            accessibilityLabel: "Play Star Snatch solo\(bestMs.map { ", best reaction \($0) milliseconds" } ?? "")",
            onPlay: { appState.openGameSetup(for: .starSnatch) },
            backdrop: { StarSnatchSpotlightBackdrop() }
        )
    }

    private func arcadePoster<Backdrop: View>(
        title: String,
        leadingCoopBadge: Bool,
        ruleTag: String,
        subtitle: String,
        subtitleColor: Color,
        buttonId: String,
        accessibilityLabel: String,
        onPlay: @escaping () -> Void,
        @ViewBuilder backdrop: () -> Backdrop
    ) -> some View {
        let paused = isMotionPaused
        return Button {
            ArcadeFeedback.shared.playButtonTap()
            onPlay()
        } label: {
            ZStack(alignment: .bottom) {
                backdrop()

                VStack {
                    HStack {
                        if leadingCoopBadge {
                            HStack(spacing: 4) {
                                Image(systemName: "person.2.fill")
                                    .font(.system(size: 10, weight: .bold))
                                Text("Co-op")
                                    .font(.system(size: 11, weight: .bold))
                            }
                            .foregroundStyle(ArcadeTheme.stageWhite)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(hex: 0x9F1239, alpha: 0.78), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color(hex: 0xFDA4AF, alpha: 0.50), lineWidth: 1))
                        }
                        Spacer()
                        posterRuleBadge(ruleTag)
                    }
                    .padding(.top, 14)
                    .padding(.horizontal, 16)
                    Spacer()
                }
                .allowsHitTesting(false)

                posterBottomScrim

                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.system(size: 31, weight: .black))
                            .fontWidth(.condensed)
                            .foregroundStyle(ArcadeTheme.stageWhite)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                        Text(subtitle)
                            .font(.system(size: 13, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(subtitleColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                    }

                    Spacer(minLength: 4)

                    posterPlayPill
                }
                .padding(16)
            }
            .frame(height: 186)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(CartridgePressStyle(depth: 1.5))
        .scrollTransition(.interactive, axis: .vertical) { content, phase in
            content
                .scaleEffect(paused || phase.isIdentity ? 1.0 : 0.985)
                .offset(y: paused ? 0 : phase.value * 8)
        }
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier(buttonId)
    }

    private var posterPlayPill: some View {
        HStack(spacing: 5) {
            Image(systemName: "play.fill")
                .font(.system(size: 11, weight: .bold))
            Text("Play")
                .font(.system(size: 14, weight: .bold))
        }
        .foregroundStyle(ArcadeTheme.stageInk)
        .padding(.horizontal, 19)
        .frame(height: 44)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(ArcadeTheme.stageWhite)
                .shadow(color: Color.black.opacity(0.30), radius: 10, y: 5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.60), lineWidth: 1)
        )
    }

    private var posterBottomScrim: some View {
        LinearGradient(
            stops: [
                .init(color: Color.clear, location: 0.0),
                .init(color: Color.black.opacity(0.32), location: 0.45),
                .init(color: Color.black.opacity(0.86), location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .allowsHitTesting(false)
    }

    private func posterRuleBadge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(ArcadeTheme.stageWhite)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.black.opacity(0.45), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 1))
    }

    private var colophonFooter: some View {
        Text("\(totalGameCount) games for solo and local Wi-Fi play")
            .font(.system(size: 12, weight: .regular))
            .foregroundStyle(ArcadeTheme.dusk)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 14)
    }
}

// MARK: - Isolated Rail & Updater Observers (Prevent Root HomeView Redraws)

private struct HomeRailActionButton: View {
    let systemImage: String
    let label: String
    let accessibilityLabel: String
    let showBadgeDot: Bool
    let isCompact: Bool
    let id: String
    let action: () -> Void

    @ScaledMetric(relativeTo: .caption2) private var railLabelSize: CGFloat = 11

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: systemImage)
                        .font(.system(size: isCompact ? 20 : 22, weight: .medium))
                        .foregroundStyle(showBadgeDot ? ArcadeTheme.gold : ArcadeTheme.stageWhite)
                        .shadow(color: Color.black.opacity(0.65), radius: 5, y: 2)
                        .frame(width: 30, height: 26)

                    if showBadgeDot {
                        Circle()
                            .fill(ArcadeTheme.coral)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().stroke(Color.black, lineWidth: 1.2))
                            .offset(x: 2, y: -1)
                    }
                }

                Text(label)
                    .font(.system(size: min(railLabelSize, 13), weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .shadow(color: Color.black.opacity(0.80), radius: 4, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(width: 56, height: isCompact ? 46 : 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(CartridgePressStyle(depth: 1))
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier(id)
    }
}

private struct HomeUpdateRailButton: View {
    @ObservedObject var updater: GitHubUpdater
    let isCompact: Bool
    let onTap: () -> Void

    var body: some View {
        #if APP_STORE_BUILD
        HomeRailActionButton(
            systemImage: "info.circle",
            label: "v\(updater.installedVersion)",
            accessibilityLabel: "About Minigames, version \(updater.installedVersion)",
            showBadgeDot: false,
            isCompact: isCompact,
            id: "home.updateButton",
            action: onTap
        )
        #else
        HomeRailActionButton(
            systemImage: updater.hasAnyUpdateAvailable ? "arrow.down.circle.fill" : "arrow.down.circle",
            label: "v\(updater.installedVersion)",
            accessibilityLabel: updater.hasAnyUpdateAvailable
                ? "Update available, installed version \(updater.installedVersion)"
                : "App updates, version \(updater.installedVersion)",
            showBadgeDot: updater.hasAnyUpdateAvailable,
            isCompact: isCompact,
            id: "home.updateButton",
            action: onTap
        )
        #endif
    }
}

#if !APP_STORE_BUILD
private struct HomeUpdateBannerSlot: View {
    @ObservedObject var updater: GitHubUpdater
    @Binding var showUpdater: Bool
    @Binding var isVisible: Bool
    @State private var handoffTask: Task<Void, Never>?

    var body: some View {
        Group {
            if updater.isUpdateAvailable, let latest = updater.latestRelease {
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    if updater.usesInAppDownloadFlow {
                        let alreadyCached = updater.downloadedIPAURL != nil && updater.downloadedVersion == updater.latestRelease?.version
                        showUpdater = true
                        if alreadyCached {
                            handoffTask?.cancel()
                            handoffTask = Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 350_000_000)
                                guard !Task.isCancelled, showUpdater else { return }
                                updater.openDownloadedIPAInInstaller()
                            }
                        } else if !updater.isDownloading {
                            updater.performOneTapUpdate()
                        }
                    } else {
                        updater.performOneTapUpdate()
                    }
                } label: {
                    HStack(spacing: 10) {
                        if updater.isDownloading {
                            ProgressView().tint(ArcadeTheme.stageInk)
                        } else {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(ArcadeTheme.stageInk)
                        }

                        Text(updater.isDownloading
                             ? "Downloading v\(latest.version) (\(Int((updater.downloadProgress * 100.0).rounded()))%)"
                             : "Version \(latest.version) is ready")
                            .font(.system(size: 13, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(ArcadeTheme.stageInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)

                        Spacer(minLength: 4)

                        Text(updater.isDownloading ? "View" : "Update")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(ArcadeTheme.stageWhite)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(ArcadeTheme.stageInk, in: Capsule())
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(minHeight: 44)
                }
                .buttonStyle(StageActionButtonStyle(variant: .tintedAccent(ArcadeTheme.gold), cornerRadius: 12))
                .accessibilityIdentifier("home.updateNowBanner")
                .padding(.top, 8)
            }
        }
        .onChange(of: updater.isUpdateAvailable) { _, available in
            isVisible = available
        }
        .onChange(of: showUpdater) { _, showing in
            if !showing {
                handoffTask?.cancel()
                handoffTask = nil
            }
        }
        .onDisappear {
            handoffTask?.cancel()
            handoffTask = nil
        }
    }
}
#endif

// MARK: - Isolated Brain Library Sections (Scopes brainSession Observation Off Root HomeView)

private struct HomeBrainLibrarySectionsView: View {
    @ObservedObject var brainSession: BrainSessionViewModel
    let isRegularWidth: Bool
    let onLaunch: (MinigameID) -> Void

    private var columnCount: Int {
        isRegularWidth ? 3 : 2
    }

    var body: some View {
        let gymGames = MinigameCatalog.lumosityGames
        let ageGames = MinigameCatalog.brainAgeGames

        VStack(alignment: .leading, spacing: 18) {
            brainGymHeader(count: gymGames.count)
                .padding(.top, 20)

            brainGymGrid(games: gymGames)

            brainAgeHeader
                .padding(.top, 20)

            brainAgeGrid(games: ageGames)
        }
    }

    private func brainGymHeader(count: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Brain gym")
                    .font(.system(size: 24, weight: .black))
                    .fontWidth(.condensed)
                    .foregroundStyle(ArcadeTheme.textPrimary)
                Text("Speed, memory, and focus")
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(ArcadeTheme.textSecondary)
            }
            Spacer()
            Text("\(count) games")
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(ArcadeTheme.dusk)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("home.lumosityHeader")
    }

    private func brainGymGrid(games: [MinigameDefinition]) -> some View {
        let cols = columnCount
        let rowStarts = stride(from: 0, to: games.count, by: cols).map { $0 }
        return VStack(spacing: 12) {
            ForEach(rowStarts, id: \.self) { startIdx in
                let endIdx = min(startIdx + cols, games.count)
                let slice = Array(games[startIdx..<endIdx])
                if slice.count == 1, let solo = slice.first {
                    // Render trailing odd tile (e.g. 7th Brain Gym game Echo Pulse) full-width so no orphan gap remains
                    brainGymTile(def: solo, isWide: true)
                } else {
                    HStack(spacing: 12) {
                        ForEach(slice) { item in
                            brainGymTile(def: item, isWide: false)
                        }
                        if slice.count < cols {
                            ForEach(0..<(cols - slice.count), id: \.self) { _ in
                                Color.clear.frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }
        }
    }

    private func brainGymTile(def: MinigameDefinition, isWide: Bool) -> some View {
        let primary = Color(hex: def.primaryHex)
        let readablePrimary = ArcadeTheme.darkReadableAccent(forHex: def.primaryHex)
        let secondary = Color(hex: def.secondaryHex)
        let bestScore = brainSession.bestScore(for: def.id)

        return Button {
            ArcadeFeedback.shared.playButtonTap()
            onLaunch(def.id)
        } label: {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    ArcadeTheme.ink
                    RadialGradient(
                        colors: [primary.opacity(0.34), secondary.opacity(0.18), Color.clear],
                        center: UnitPoint(x: isWide ? 0.90 : 0.85, y: 0.16),
                        startRadius: 8,
                        endRadius: isWide ? 220 : 150
                    )
                }

                BrainGymWatermark(gameId: def.id, tint: primary)
                    .frame(width: isWide ? 96 : 78, height: isWide ? 96 : 78)
                    .padding(.top, isWide ? 16 : 22)
                    .padding(.trailing, isWide ? 18 : 4)
                    .allowsHitTesting(false)

                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.55)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center) {
                        Image(systemName: def.systemImage)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(ArcadeTheme.stageWhite)
                            .frame(width: 28, height: 28)

                        Spacer(minLength: 4)

                        ruleTag(for: def.id, isPaper: false)
                    }

                    Spacer(minLength: isWide ? 8 : 14)

                    Text(displayTitle(for: def))
                        .font(.system(size: isWide ? 19 : 17, weight: .black))
                        .fontWidth(.condensed)
                        .foregroundStyle(ArcadeTheme.stageWhite)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Text(conciseSubtitle(for: def.id))
                        .font(.system(size: isWide ? 12.5 : 11.5, weight: .regular))
                        .foregroundStyle(ArcadeTheme.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(.top, 2)

                    Spacer(minLength: isWide ? 6 : 10)

                    HStack {
                        if bestScore > 0 {
                            Text("Best \(bestScore)")
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(readablePrimary)
                        } else {
                            Text(skillLabel(for: def.id))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(ArcadeTheme.sand)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ArcadeTheme.stageWhite.opacity(0.82))
                    }
                }
                .padding(isWide ? 14 : 13)
            }
            .frame(maxWidth: .infinity)
            .frame(height: isWide ? 128 : 152)
            .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.13), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.32), radius: 10, y: 5)
        }
        .buttonStyle(CartridgePressStyle(depth: 1.5))
        .accessibilityLabel("Play \(displayTitle(for: def)), \(def.id.usesLives ? "3 lives, no timer" : "timed")\(bestScore > 0 ? ", best score \(bestScore)" : "")")
        .accessibilityIdentifier("home.\(def.id.rawValue)SoloButton")
    }

    private var brainAgeHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Brain Age")
                    .font(.system(size: 25, weight: .bold, design: .serif))
                    .foregroundStyle(ArcadeTheme.paper)
                Text("Classic notebook training drills")
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(ArcadeTheme.textSecondary)
            }
            Spacer()
            Text("Rated 20–80")
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color(hex: 0xFFCCC7))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(ArcadeTheme.stampRed.opacity(0.28), in: Capsule())
                .overlay(Capsule().strokeBorder(ArcadeTheme.stampRed.opacity(0.50), lineWidth: 1))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("home.brainAgeHeader")
    }

    private func brainAgeGrid(games: [MinigameDefinition]) -> some View {
        let cols = columnCount
        let rowStarts = stride(from: 0, to: games.count, by: cols).map { $0 }
        return VStack(spacing: 12) {
            ForEach(rowStarts, id: \.self) { startIdx in
                let endIdx = min(startIdx + cols, games.count)
                let slice = Array(games[startIdx..<endIdx])
                HStack(spacing: 12) {
                    ForEach(slice) { item in
                        brainAgeCard(def: item)
                    }
                    if slice.count < cols {
                        ForEach(0..<(cols - slice.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }

    private func brainAgeCard(def: MinigameDefinition) -> some View {
        let secondary = Color(hex: def.secondaryHex)
        let bestAge = brainSession.bestBrainAge(for: def.id)

        return Button {
            ArcadeFeedback.shared.playButtonTap()
            onLaunch(def.id)
        } label: {
            ZStack {
                NotebookCardBackground()

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        Image(systemName: def.systemImage)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                        Spacer(minLength: 4)

                        if let age = bestAge {
                            VStack(spacing: -2) {
                                Text("AGE")
                                    .font(.system(size: 7.5, weight: .black))
                                Text("\(age)")
                                    .font(.system(size: 12, weight: .black))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(ArcadeTheme.stampRed)
                            .frame(width: 34, height: 34)
                            .overlay(Circle().stroke(ArcadeTheme.stampRed, lineWidth: 1.7))
                            .rotationEffect(.degrees(-8))
                            .accessibilityHidden(true)
                        } else {
                            ruleTag(for: def.id, isPaper: true)
                        }
                    }

                    Spacer(minLength: 10)

                    Text(displayTitle(for: def))
                        .font(.system(size: 15.5, weight: .bold, design: .serif))
                        .foregroundStyle(ArcadeTheme.paperInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Text(conciseSubtitle(for: def.id))
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(ArcadeTheme.paperMuted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(.top, 2)

                    Spacer(minLength: 8)

                    HStack {
                        Text(skillLabel(for: def.id))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(secondary)
                        Spacer()
                        Image(systemName: "play.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(secondary, in: Circle())
                    }
                }
                .padding(.leading, 18)
                .padding(.trailing, 12)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(ArcadeTheme.sand.opacity(0.65), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.28), radius: 10, y: 5)
        }
        .buttonStyle(CartridgePressStyle(depth: 1.5))
        .accessibilityLabel("Play \(displayTitle(for: def)), \(def.id.usesLives ? "3 lives, no timer" : "timed")\(bestAge.map { ", best brain age \($0)" } ?? "")")
        .accessibilityIdentifier("home.\(def.id.rawValue)SoloButton")
    }

    @ViewBuilder
    private func ruleTag(for id: MinigameID, isPaper: Bool) -> some View {
        if id.usesLives {
            HStack(spacing: 3) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 9, weight: .bold))
                Text("\(id.defaultLivesCount)")
                    .font(.system(size: 11, weight: .bold))
                    .monospacedDigit()
            }
            .foregroundStyle(isPaper ? ArcadeTheme.stampRedDeep : ArcadeTheme.coralSoft)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                (isPaper ? ArcadeTheme.stampRed.opacity(0.08) : Color(hex: 0xFF4D6D, alpha: 0.20)),
                in: Capsule()
            )
        } else {
            Text("60s")
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(isPaper ? ArcadeTheme.paperMuted : ArcadeTheme.textSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    (isPaper ? Color.black.opacity(0.06) : Color.white.opacity(0.09)),
                    in: Capsule()
                )
        }
    }

    private func displayTitle(for def: MinigameDefinition) -> String {
        switch def.id {
        case .speedMatch: return "Speed Match"
        case .memoryMatrix: return "Memory Matrix"
        case .lostInMigration: return "Lost in Migration"
        case .colorMatch: return "Color Match"
        case .chalkboardChallenge: return "Chalkboard"
        case .ebbAndFlow: return "Ebb & Flow"
        case .echoPulse: return "Echo Pulse"
        case .lowToHigh: return "Low to High"
        case .headCount: return "Head Count"
        case .triangleMath: return "Triangle Math"
        case .connectMaze: return "Connect Maze"
        case .numberCruncher: return "Number Cruncher"
        case .timeLapse: return "Time Lapse"
        default: return def.shortTitle
        }
    }

    private func conciseSubtitle(for id: MinigameID) -> String {
        switch id {
        case .speedMatch: return "Match each card to the last"
        case .memoryMatrix: return "Recall the glowing tile grid"
        case .lostInMigration: return "Swipe the center bird's path"
        case .colorMatch: return "Word meaning vs ink color"
        case .chalkboardChallenge: return "Pick the greater equation"
        case .ebbAndFlow: return "Swipe leaf direction or drift"
        case .echoPulse: return "Repeat the glowing resonator ring"
        case .lowToHigh: return "Tap 1 to hide, recall in order"
        case .headCount: return "Track who stays inside"
        case .triangleMath: return "Solve down to the tip"
        case .connectMaze: return "Link A, 1, B, 2 in order"
        case .numberCruncher: return "Count moving digits fast"
        case .timeLapse: return "Find elapsed clock time"
        default: return ""
        }
    }

    private func skillLabel(for id: MinigameID) -> String {
        switch id {
        case .speedMatch: return "Speed"
        case .memoryMatrix: return "Memory"
        case .lostInMigration: return "Attention"
        case .colorMatch: return "Flexibility"
        case .chalkboardChallenge: return "Logic"
        case .ebbAndFlow: return "Switching"
        case .echoPulse: return "Sequence"
        case .lowToHigh: return "Memory"
        case .headCount: return "Tracking"
        case .triangleMath: return "Arithmetic"
        case .connectMaze: return "Agility"
        case .numberCruncher: return "Attention"
        case .timeLapse: return "Time"
        default: return "Arcade"
        }
    }
}

// MARK: - Interactive Hero Character Constellation Stage

private struct PartyConstellationStage: View {
    let selected: PlayableCharacter
    let extraFaces: [UIImage]
    let totalGameCount: Int
    let isCompact: Bool
    let isMotionPaused: Bool
    let allowTransitionMotion: Bool

    @State private var swapRingScale: CGFloat = 0.88
    @State private var swapRingOpacity: Double = 0.0

    var body: some View {
        let others = selected.otherCharacters
        let angles: [Double] = [-2.52, -0.58, 2.38]

        ZStack {
            // Static concentric orbital stage rings (kept outside TimelineView)
            Canvas { context, size in
                let center = CGPoint(x: size.width * 0.50, y: size.height * 0.50)
                let baseR = min(size.width, size.height) * 0.28
                for ring in 1...3 {
                    let r = baseR * CGFloat(ring) * 0.62
                    let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                    context.stroke(
                        Path(ellipseIn: rect),
                        with: .color(Color.white.opacity(ring == 1 ? 0.20 : (ring == 2 ? 0.11 : 0.06))),
                        lineWidth: 1.0
                    )
                }
            }

            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let cx = w * 0.50
                let cy = h * 0.50
                let heroDim: CGFloat = isCompact ? min(88, h * 0.44) : min(114, h * 0.36)
                let satDim: CGFloat = heroDim * 0.57
                let orbitX = min(w * 0.36, heroDim * 1.18)
                let orbitY = min(h * 0.31, heroDim * 0.86)

                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: isMotionPaused)) { _ in
                    let t = isMotionPaused ? 0.0 : MonotonicClock.nowSeconds()

                    ZStack {
                        // Soft floating warm bokeh motes
                        Canvas { context, size in
                            let center = CGPoint(x: size.width * 0.50, y: size.height * 0.50)
                            let baseR = min(size.width, size.height) * 0.28
                            let motes: [(angle: Double, dist: CGFloat, radius: CGFloat, alpha: Double)] = [
                                (0.6, 1.15, 10, 0.16),
                                (2.2, 1.32, 14, 0.12),
                                (3.9, 1.08, 8, 0.18),
                                (5.1, 1.40, 12, 0.11)
                            ]
                            for (i, m) in motes.enumerated() {
                                let drift = sin(t * 0.7 + Double(i) * 1.6) * 0.12
                                let px = center.x + CGFloat(cos(m.angle + drift)) * baseR * m.dist
                                let py = center.y + CGFloat(sin(m.angle + drift)) * baseR * m.dist * 0.85
                                let rect = CGRect(x: px - m.radius, y: py - m.radius, width: m.radius * 2, height: m.radius * 2)
                                context.fill(Path(ellipseIn: rect), with: .color(Color.white.opacity(m.alpha)))
                            }
                        }

                        // Three orbiting party characters (fixed layout positions + GPU offset bob)
                        ForEach(Array(others.enumerated()), id: \.element.id) { idx, friend in
                            let angle = angles[idx % angles.count]
                            let bob = isMotionPaused ? CGFloat(0) : CGFloat(sin(t * 1.35 + Double(idx) * 2.1) * 5.0)
                            let px = cx + CGFloat(cos(angle)) * orbitX
                            let py = cy + CGFloat(sin(angle)) * orbitY

                            portraitBubble(
                                image: CharacterPortraitCache.portrait(for: friend),
                                fill: friend.primaryColor.opacity(0.82),
                                diameter: satDim,
                                ringWidth: 2.0,
                                ringOpacity: 0.72,
                                includeDefaultShadow: true
                            )
                            .position(x: px, y: py)
                            .offset(y: bob)
                        }

                        // Optional custom Wanted! face satellite in lower-right balance spot
                        if let customImg = extraFaces.first {
                            let bob = isMotionPaused ? CGFloat(0) : CGFloat(sin(t * 1.2 + 4.0) * 4.5)
                            portraitBubble(
                                image: customImg,
                                fill: Color.black.opacity(0.84),
                                diameter: satDim * 0.88,
                                ringWidth: 1.8,
                                ringOpacity: 0.65,
                                includeDefaultShadow: true
                            )
                            .position(x: cx + orbitX * 0.78, y: cy + orbitY * 0.76)
                            .offset(y: bob)
                        } else {
                            let bob = isMotionPaused ? CGFloat(0) : CGFloat(sin(t * 1.15 + 3.6) * 4.0)
                            VStack(spacing: -1) {
                                Image(systemName: "gamecontroller.fill")
                                    .font(.system(size: satDim * 0.28, weight: .semibold))
                                Text("\(totalGameCount)")
                                    .font(.system(size: satDim * 0.25, weight: .black))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(ArcadeTheme.stageWhite)
                            .frame(width: satDim * 0.86, height: satDim * 0.86)
                            .background(Color.black.opacity(0.48), in: Circle())
                            .overlay(Circle().stroke(Color.white.opacity(0.42), lineWidth: 1.4))
                            .shadow(color: Color.black.opacity(0.32), radius: 8, y: 4)
                            .position(x: cx + orbitX * 0.76, y: cy + orbitY * 0.72)
                            .offset(y: bob)
                        }

                        // Centerpiece spotlight character (single Hero Portrait Float shadow + subtle swap halo)
                        let heroBob = isMotionPaused ? CGFloat(0) : CGFloat(sin(t * 1.1) * 3.5)
                        VStack(spacing: 6) {
                            ZStack {
                                if allowTransitionMotion && swapRingOpacity > 0.005 {
                                    Circle()
                                        .stroke(Color.white.opacity(swapRingOpacity), lineWidth: 2.0)
                                        .frame(width: heroDim, height: heroDim)
                                        .scaleEffect(swapRingScale)
                                }

                                portraitBubble(
                                    image: CharacterPortraitCache.portrait(for: selected),
                                    fill: selected.primaryColor,
                                    diameter: heroDim,
                                    ringWidth: 3.2,
                                    ringOpacity: 0.96,
                                    includeDefaultShadow: false
                                )
                                .shadow(color: Color.black.opacity(0.46), radius: 20, y: 12)
                                .id(selected)
                                .transition(allowTransitionMotion ? .scale(scale: 0.84).combined(with: .opacity) : .identity)
                            }

                            Text(selected.displayName)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(ArcadeTheme.stageWhite)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.48), in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
                        }
                        .position(x: cx, y: cy + 4)
                        .offset(y: heroBob)
                    }
                }
            }
        }
        .task(id: selected) {
            guard allowTransitionMotion else {
                swapRingOpacity = 0.0
                return
            }
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) {
                swapRingScale = 0.92
                swapRingOpacity = 0.56
            }
            await Task.yield()
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.44)) {
                swapRingScale = 1.42
                swapRingOpacity = 0.0
            }
        }
    }

    private func portraitBubble(
        image: UIImage,
        fill: Color,
        diameter: CGFloat,
        ringWidth: CGFloat,
        ringOpacity: Double,
        includeDefaultShadow: Bool
    ) -> some View {
        ZStack {
            Circle().fill(fill)
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .padding(diameter * 0.11)
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.white.opacity(ringOpacity), lineWidth: ringWidth))
        .shadow(
            color: includeDefaultShadow ? Color.black.opacity(0.36) : .clear,
            radius: includeDefaultShadow ? 12 : 0,
            y: includeDefaultShadow ? 6 : 0
        )
    }
}

// MARK: - Below-Fold Full-Bleed Poster Artwork (Zero Ray Motifs)

private struct WantedSpotlightBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0xF09B24), Color(hex: 0x992F0C), Color(hex: 0x160906)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Canvas { context, size in
                let center = CGPoint(x: size.width * 0.50, y: size.height * 0.44)

                var beam = Path()
                beam.move(to: CGPoint(x: size.width * 0.36, y: 0))
                beam.addLine(to: CGPoint(x: size.width * 0.64, y: 0))
                beam.addLine(to: CGPoint(x: size.width * 0.84, y: size.height * 0.86))
                beam.addLine(to: CGPoint(x: size.width * 0.16, y: size.height * 0.86))
                beam.closeSubpath()
                context.fill(
                    beam,
                    with: .linearGradient(
                        Gradient(colors: [Color(hex: 0xFFE89E, alpha: 0.30), Color(hex: 0xF59E0B, alpha: 0.08), .clear]),
                        startPoint: CGPoint(x: size.width * 0.50, y: 0),
                        endPoint: CGPoint(x: size.width * 0.50, y: size.height * 0.86)
                    )
                )

                let glow = GraphicsContext.Shading.radialGradient(
                    Gradient(colors: [Color(hex: 0xFFE58F, alpha: 0.62), Color(hex: 0xF59E0B, alpha: 0.18), Color.clear]),
                    center: center,
                    startRadius: 8,
                    endRadius: size.width * 0.50
                )
                context.fill(Path(CGRect(origin: .zero, size: size)), with: glow)

                let archRect = CGRect(x: size.width * 0.08, y: 12, width: size.width * 0.84, height: size.height * 1.15)
                context.stroke(
                    Path(ellipseIn: archRect),
                    with: .color(Color(hex: 0xFFE4A0, alpha: 0.16)),
                    lineWidth: 1.5
                )

                let innerR: CGFloat = 42
                let outerR: CGFloat = 68
                context.stroke(
                    Path(ellipseIn: CGRect(x: center.x - innerR, y: center.y - innerR, width: innerR * 2, height: innerR * 2)),
                    with: .color(Color.white.opacity(0.34)),
                    style: StrokeStyle(lineWidth: 1.6, dash: [5, 5])
                )
                context.stroke(
                    Path(ellipseIn: CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)),
                    with: .color(Color.white.opacity(0.14)),
                    lineWidth: 1.0
                )

                let dots: [(x: CGFloat, y: CGFloat, r: CGFloat, a: Double)] = [
                    (0.11, 0.22, 22, 0.14),
                    (0.88, 0.26, 28, 0.12),
                    (0.22, 0.60, 12, 0.15),
                    (0.76, 0.56, 15, 0.12),
                    (0.34, 0.16, 9, 0.18),
                    (0.67, 0.20, 7, 0.20)
                ]
                for d in dots {
                    let rect = CGRect(x: size.width * d.x - d.r, y: size.height * d.y - d.r, width: d.r * 2, height: d.r * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(Color(hex: 0xFFF3C4, alpha: d.a)))
                }
            }

            StageFilmGrainOverlay(opacity: 0.036)
        }
    }
}

private struct TimberSpotlightBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x1A7250), Color(hex: 0x0B3224), Color(hex: 0x08120E)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Canvas { context, size in
                let moonGlow = GraphicsContext.Shading.radialGradient(
                    Gradient(colors: [Color(hex: 0xA7F3D0, alpha: 0.30), Color(hex: 0x34D399, alpha: 0.08), Color.clear]),
                    center: CGPoint(x: size.width * 0.22, y: size.height * 0.24),
                    startRadius: 6,
                    endRadius: 170
                )
                context.fill(Path(CGRect(origin: .zero, size: size)), with: moonGlow)

                let mx = size.width * 0.14, my = size.height * 0.24
                context.fill(Path(ellipseIn: CGRect(x: mx - 13, y: my - 13, width: 26, height: 26)), with: .color(Color(hex: 0xECFDF5, alpha: 0.36)))

                var farHill = Path()
                farHill.move(to: CGPoint(x: 0, y: size.height))
                farHill.addLine(to: CGPoint(x: 0, y: size.height * 0.56))
                farHill.addQuadCurve(to: CGPoint(x: size.width * 0.44, y: size.height * 0.42), control: CGPoint(x: size.width * 0.22, y: size.height * 0.28))
                farHill.addQuadCurve(to: CGPoint(x: size.width, y: size.height * 0.44), control: CGPoint(x: size.width * 0.72, y: size.height * 0.54))
                farHill.addLine(to: CGPoint(x: size.width, y: size.height))
                farHill.closeSubpath()
                context.fill(farHill, with: .color(Color(hex: 0x08261B, alpha: 0.48)))

                var hill = Path()
                hill.move(to: CGPoint(x: 0, y: size.height))
                hill.addLine(to: CGPoint(x: 0, y: size.height * 0.66))
                hill.addQuadCurve(to: CGPoint(x: size.width * 0.55, y: size.height * 0.58), control: CGPoint(x: size.width * 0.28, y: size.height * 0.42))
                hill.addQuadCurve(to: CGPoint(x: size.width, y: size.height * 0.50), control: CGPoint(x: size.width * 0.78, y: size.height * 0.36))
                hill.addLine(to: CGPoint(x: size.width, y: size.height))
                hill.closeSubpath()
                context.fill(hill, with: .color(Color(hex: 0x051811, alpha: 0.66)))

                for (xf, ph) in [(0.34, 48.0), (0.42, 36.0), (0.91, 56.0)] as [(CGFloat, CGFloat)] {
                    let px = size.width * xf
                    let py = size.height * 0.74
                    var p = Path()
                    p.move(to: CGPoint(x: px, y: py - ph))
                    p.addLine(to: CGPoint(x: px + ph * 0.34, y: py))
                    p.addLine(to: CGPoint(x: px - ph * 0.34, y: py))
                    p.closeSubpath()
                    context.fill(p, with: .color(Color(hex: 0x051912, alpha: 0.75)))
                }

                let trunkW: CGFloat = 42
                let trunkX = size.width * 0.73 - trunkW * 0.5
                let trunkRect = CGRect(x: trunkX, y: -4, width: trunkW, height: size.height + 8)
                context.fill(
                    Path(trunkRect),
                    with: .linearGradient(
                        Gradient(colors: [Color(hex: 0x523018), Color(hex: 0x8F5932), Color(hex: 0x4A2913)]),
                        startPoint: CGPoint(x: trunkRect.minX, y: 0),
                        endPoint: CGPoint(x: trunkRect.maxX, y: 0)
                    )
                )
                context.fill(Path(roundedRect: CGRect(x: trunkX + 11, y: 18, width: 4, height: 52), cornerRadius: 2), with: .color(Color.black.opacity(0.20)))
                var notch = Path()
                notch.move(to: CGPoint(x: trunkX - 1, y: size.height * 0.48))
                notch.addLine(to: CGPoint(x: trunkX + 16, y: size.height * 0.55))
                notch.addLine(to: CGPoint(x: trunkX - 1, y: size.height * 0.62))
                notch.closeSubpath()
                context.fill(notch, with: .color(Color(hex: 0xF5D48E)))

                let leftBranch = CGRect(x: trunkX - 50, y: size.height * 0.24, width: 52, height: 12)
                context.fill(Path(roundedRect: leftBranch, cornerRadius: 6), with: .color(Color(hex: 0x6B3E20)))
                context.fill(Path(ellipseIn: CGRect(x: trunkX - 70, y: size.height * 0.15, width: 38, height: 22)), with: .color(Color(hex: 0x1FA65B)))
                context.fill(Path(ellipseIn: CGRect(x: trunkX - 56, y: size.height * 0.11, width: 44, height: 25)), with: .color(Color(hex: 0x34E082)))

                let rightBranch = CGRect(x: trunkX + trunkW - 2, y: size.height * 0.48, width: 48, height: 12)
                context.fill(Path(roundedRect: rightBranch, cornerRadius: 6), with: .color(Color(hex: 0x563118)))
                context.fill(Path(ellipseIn: CGRect(x: trunkX + trunkW + 10, y: size.height * 0.39, width: 46, height: 24)), with: .color(Color(hex: 0x22B264)))
                context.fill(Path(ellipseIn: CGRect(x: trunkX + trunkW + 18, y: size.height * 0.35, width: 32, height: 18)), with: .color(Color(hex: 0x4CE892, alpha: 0.85)))

                let chips: [(x: CGFloat, y: CGFloat, s: CGFloat)] = [
                    (trunkX - 18, size.height * 0.52, 11),
                    (trunkX - 42, size.height * 0.44, 9),
                    (trunkX - 30, size.height * 0.63, 8),
                    (trunkX - 56, size.height * 0.56, 6.5)
                ]
                for c in chips {
                    var tri = Path()
                    tri.move(to: CGPoint(x: c.x, y: c.y))
                    tri.addLine(to: CGPoint(x: c.x - c.s, y: c.y + c.s * 0.42))
                    tri.addLine(to: CGPoint(x: c.x - c.s * 0.15, y: c.y + c.s))
                    tri.closeSubpath()
                    context.fill(tri, with: .color(Color(hex: 0xFCE096, alpha: 0.92)))
                }
                for (fx, fy, fr) in [(0.26, 0.42, 4.0), (0.48, 0.28, 3.2), (0.58, 0.58, 3.8)] as [(CGFloat, CGFloat, CGFloat)] {
                    context.fill(Path(ellipseIn: CGRect(x: size.width * fx - fr, y: size.height * fy - fr, width: fr * 2, height: fr * 2)), with: .color(Color(hex: 0xFEF08A, alpha: 0.45)))
                }
            }

            StageFilmGrainOverlay(opacity: 0.032)
        }
    }
}

private struct ColorDropSpotlightBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x1E1B4B), Color(hex: 0x0F172A), Color(hex: 0x190915)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Canvas { context, size in
                let chuteX = size.width * 0.72
                let chuteHalfW: CGFloat = 34
                let thresholdY = size.height * 0.80

                let cyanGlow = GraphicsContext.Shading.radialGradient(
                    Gradient(colors: [Color(hex: 0x06B6D4, alpha: 0.34), Color(hex: 0x38BDF8, alpha: 0.08), Color.clear]),
                    center: CGPoint(x: chuteX, y: size.height * 0.24),
                    startRadius: 8,
                    endRadius: 145
                )
                context.fill(Path(CGRect(origin: .zero, size: size)), with: cyanGlow)

                let laserGlow = GraphicsContext.Shading.radialGradient(
                    Gradient(colors: [Color(hex: 0xFF4757, alpha: 0.36), Color.clear]),
                    center: CGPoint(x: chuteX, y: thresholdY),
                    startRadius: 4,
                    endRadius: 110
                )
                context.fill(Path(CGRect(origin: .zero, size: size)), with: laserGlow)

                // Illuminated central chute lane & rails
                let laneRect = CGRect(x: chuteX - chuteHalfW, y: 0, width: chuteHalfW * 2, height: thresholdY)
                context.fill(Path(laneRect), with: .color(Color.black.opacity(0.42)))
                for sign in [-1.0, 1.0] {
                    let rx = chuteX + CGFloat(sign) * chuteHalfW
                    var rail = Path()
                    rail.move(to: CGPoint(x: rx, y: 0))
                    rail.addLine(to: CGPoint(x: rx, y: thresholdY))
                    context.stroke(rail, with: .color(Color(hex: 0x38BDF8, alpha: 0.45)), lineWidth: 1.8)
                }

                // Glowing crimson laser threshold beam
                var laser = Path()
                laser.move(to: CGPoint(x: chuteX - 66, y: thresholdY))
                laser.addLine(to: CGPoint(x: chuteX + 66, y: thresholdY))
                context.stroke(laser, with: .color(Color(hex: 0xFF4757, alpha: 0.42)), lineWidth: 7)
                context.stroke(laser, with: .color(Color(hex: 0xFF6B7B, alpha: 0.95)), lineWidth: 2.2)

                // Vertical spine behind falling jewel orbs
                var spine = Path()
                spine.move(to: CGPoint(x: chuteX, y: 12))
                spine.addLine(to: CGPoint(x: chuteX, y: size.height * 0.62))
                context.stroke(spine, with: .color(Color.white.opacity(0.22)), lineWidth: 4)

                // Falling chain of 4 glossy jewel orbs (Gold, Green, Blue, Red active target)
                let orbs: [(y: CGFloat, r: CGFloat, light: UInt32, mid: UInt32, deep: UInt32, isTarget: Bool)] = [
                    (size.height * 0.14, 15, 0xFEF08A, 0xFFBE2E, 0xB45309, false),
                    (size.height * 0.29, 15.5, 0xA7F3D0, 0x2ED47A, 0x0E7A40, false),
                    (size.height * 0.44, 16, 0xBAE6FD, 0x38BDF8, 0x0C5B9E, false),
                    (size.height * 0.60, 18.5, 0xFF9AA2, 0xFF4757, 0xA81628, true)
                ]
                for orb in orbs {
                    let c = CGPoint(x: chuteX, y: orb.y)
                    let rect = CGRect(x: c.x - orb.r, y: c.y - orb.r, width: orb.r * 2, height: orb.r * 2)
                    if orb.isTarget {
                        let ringR = orb.r + 5
                        let ringRect = CGRect(x: c.x - ringR, y: c.y - ringR, width: ringR * 2, height: ringR * 2)
                        context.stroke(
                            Path(ellipseIn: ringRect),
                            with: .color(Color.white.opacity(0.84)),
                            style: StrokeStyle(lineWidth: 1.8, dash: [5, 4])
                        )
                    }
                    context.fill(
                        Path(ellipseIn: rect),
                        with: .radialGradient(
                            Gradient(colors: [Color(hex: orb.light), Color(hex: orb.mid), Color(hex: orb.deep)]),
                            center: CGPoint(x: c.x - orb.r * 0.3, y: c.y - orb.r * 0.32),
                            startRadius: 2,
                            endRadius: orb.r * 1.15
                        )
                    )
                    context.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(orb.isTarget ? 0.90 : 0.44)), lineWidth: orb.isTarget ? 1.8 : 1.0)
                }

                // Luminous pop sparks floating left of the chute
                let sparks: [(CGFloat, CGFloat, CGFloat, UInt32)] = [
                    (0.24, 0.26, 4.5, 0xFF4757),
                    (0.36, 0.38, 3.6, 0x38BDF8),
                    (0.48, 0.22, 4.0, 0xFFBE2E),
                    (0.42, 0.56, 3.4, 0x2ED47A),
                    (0.18, 0.50, 3.2, 0xFF5E7E)
                ]
                for (xf, yf, sr, hex) in sparks {
                    let rect = CGRect(x: size.width * xf - sr, y: size.height * yf - sr, width: sr * 2, height: sr * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(Color(hex: hex, alpha: 0.60)))
                }
            }

            StageFilmGrainOverlay(opacity: 0.032)
        }
    }
}

private struct MathleticsSpotlightBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x1D7AE2), Color(hex: 0x0B2E68), Color(hex: 0x08101C)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Canvas { context, size in
                let glow = GraphicsContext.Shading.radialGradient(
                    Gradient(colors: [Color(hex: 0x7FD4FF, alpha: 0.36), Color(hex: 0x38BDF8, alpha: 0.10), Color.clear]),
                    center: CGPoint(x: size.width * 0.74, y: size.height * 0.36),
                    startRadius: 8,
                    endRadius: 165
                )
                context.fill(Path(CGRect(origin: .zero, size: size)), with: glow)

                for i in 0..<5 {
                    let y0 = size.height * CGFloat(0.24 + Double(i) * 0.16)
                    let y1 = size.height * CGFloat(-0.04 + Double(i) * 0.13)
                    var lane = Path()
                    lane.move(to: CGPoint(x: -10, y: y0))
                    lane.addQuadCurve(
                        to: CGPoint(x: size.width + 10, y: y1),
                        control: CGPoint(x: size.width * 0.52, y: (y0 + y1) * 0.5 + 14)
                    )
                    context.stroke(
                        lane,
                        with: .color((i == 2 ? Color(hex: 0x7FD4FF) : Color.white).opacity(i % 2 == 0 ? 0.22 : 0.10)),
                        style: StrokeStyle(lineWidth: i == 2 ? 2.2 : 1.4, dash: i % 2 == 0 ? [] : [9, 8])
                    )
                }

                let ringC = CGPoint(x: size.width * 0.74, y: size.height * 0.42)
                context.stroke(
                    Path(ellipseIn: CGRect(x: ringC.x - 54, y: ringC.y - 54, width: 108, height: 108)),
                    with: .color(Color(hex: 0xBAE6FD, alpha: 0.18)),
                    lineWidth: 2.0
                )
                context.stroke(
                    Path(ellipseIn: CGRect(x: ringC.x - 36, y: ringC.y - 36, width: 72, height: 72)),
                    with: .color(Color.white.opacity(0.12)),
                    lineWidth: 1.0
                )
            }

            VStack {
                HStack {
                    Spacer()
                    ZStack {
                        equationCard("2 + 23", angle: -8, offsetX: -48, offsetY: -12, opacity: 0.76)
                        equationCard("4 × 10", angle: 5, offsetX: -12, offsetY: 18, opacity: 0.94)
                        equationCard("= 40", angle: -3, offsetX: 30, offsetY: -6, opacity: 0.66)
                    }
                    .padding(.trailing, 32)
                    .padding(.top, 46)
                }
                Spacer()
            }
            .allowsHitTesting(false)

            StageFilmGrainOverlay(opacity: 0.032)
        }
    }

    private func equationCard(_ text: String, angle: Double, offsetX: CGFloat, offsetY: CGFloat, opacity: Double) -> some View {
        Text(text)
            .font(.system(size: 15, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(opacity))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.26), lineWidth: 1)
            )
            .rotationEffect(.degrees(angle))
            .offset(x: offsetX, y: offsetY)
    }
}

private struct OverloadSpotlightBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0xBE123C), Color(hex: 0x5B0D24), Color(hex: 0x12070B)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Canvas { context, size in
                let core = CGPoint(x: size.width * 0.72, y: size.height * 0.44)

                // Ambient plasma furnace glow (radial only, zero starburst wedges)
                let aura = GraphicsContext.Shading.radialGradient(
                    Gradient(colors: [
                        Color(hex: 0xFDE68A, alpha: 0.78),
                        Color(hex: 0xFB7185, alpha: 0.42),
                        Color(hex: 0x881337, alpha: 0.12),
                        Color.clear
                    ]),
                    center: core,
                    startRadius: 6,
                    endRadius: 148
                )
                context.fill(Path(CGRect(origin: .zero, size: size)), with: aura)

                // Subtle bulkhead grid lines anchoring the reactor chamber
                var grid = Path()
                for row in 1...3 {
                    let y = size.height * CGFloat(row) * 0.25
                    grid.move(to: CGPoint(x: 0, y: y))
                    grid.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(grid, with: .color(Color.white.opacity(0.06)), lineWidth: 1.0)

                // Coolant conduits feeding left-to-right into the reactor ring
                for offset in [-22.0, 0.0, 22.0] as [CGFloat] {
                    var pipe = Path()
                    pipe.move(to: CGPoint(x: -6, y: core.y + offset * 1.45))
                    pipe.addQuadCurve(
                        to: CGPoint(x: core.x - 44, y: core.y + offset * 0.55),
                        control: CGPoint(x: size.width * 0.34, y: core.y + offset * 0.65)
                    )
                    context.stroke(
                        pipe,
                        with: .color(offset == 0 ? Color(hex: 0x67E8F9, alpha: 0.42) : Color(hex: 0xFDA4AF, alpha: 0.22)),
                        style: StrokeStyle(lineWidth: offset == 0 ? 3.2 : 2.0, lineCap: .round)
                    )
                }

                // Concentric containment gimbal rings
                for (r, width, dash, alpha) in [
                    (62.0, 1.5, [8.0, 6.0], 0.34),
                    (46.0, 2.6, [22.0, 9.0], 0.58),
                    (31.0, 1.4, [], 0.42)
                ] as [(CGFloat, CGFloat, [CGFloat], Double)] {
                    let rect = CGRect(x: core.x - r, y: core.y - r, width: r * 2, height: r * 2)
                    context.stroke(
                        Path(ellipseIn: rect),
                        with: .color(Color(hex: 0xFFE4E6, alpha: alpha)),
                        style: StrokeStyle(lineWidth: width, lineCap: .round, dash: dash)
                    )
                }

                // Hot inner plasma sphere
                let sphereRect = CGRect(x: core.x - 20, y: core.y - 20, width: 40, height: 40)
                context.fill(
                    Path(ellipseIn: sphereRect),
                    with: .radialGradient(
                        Gradient(colors: [Color.white, Color(hex: 0xFDE047), Color(hex: 0xF43F5E)]),
                        center: CGPoint(x: core.x - 4, y: core.y - 4),
                        startRadius: 2,
                        endRadius: 22
                    )
                )

                // Soft glowing reactor bokeh embers
                for (nx, ny, r, a, isCyan) in [
                    (0.22, 0.28, 7.0, 0.24, true),
                    (0.38, 0.58, 5.0, 0.28, true),
                    (0.54, 0.24, 9.0, 0.18, false),
                    (0.89, 0.26, 12.0, 0.16, false),
                    (0.49, 0.64, 4.5, 0.26, false)
                ] as [(CGFloat, CGFloat, CGFloat, Double, Bool)] {
                    let rect = CGRect(x: size.width * nx - r, y: size.height * ny - r, width: r * 2, height: r * 2)
                    context.fill(
                        Path(ellipseIn: rect),
                        with: .color(Color(hex: isCyan ? 0xA5F3FC : 0xFECDD3, alpha: a))
                    )
                }
            }

            StageFilmGrainOverlay(opacity: 0.036)
        }
    }
}

private struct StarSnatchSpotlightBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x3B1D6A), Color(hex: 0x1A0F35), Color(hex: 0x090612)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Canvas { context, size in
                let domeCenter = CGPoint(x: size.width * 0.72, y: size.height * 0.46)

                // Distant twilight ridge silhouettes
                var farRidge = Path()
                farRidge.move(to: CGPoint(x: 0, y: size.height))
                farRidge.addLine(to: CGPoint(x: 0, y: size.height * 0.62))
                farRidge.addQuadCurve(to: CGPoint(x: size.width * 0.48, y: size.height * 0.48), control: CGPoint(x: size.width * 0.24, y: size.height * 0.36))
                farRidge.addQuadCurve(to: CGPoint(x: size.width, y: size.height * 0.56), control: CGPoint(x: size.width * 0.74, y: size.height * 0.60))
                farRidge.addLine(to: CGPoint(x: size.width, y: size.height))
                farRidge.closeSubpath()
                context.fill(farRidge, with: .color(Color(hex: 0x120A26, alpha: 0.62)))

                // Golden ambient bloom behind the glass cloche
                let glow = GraphicsContext.Shading.radialGradient(
                    Gradient(colors: [
                        Color(hex: 0xFDE68A, alpha: 0.58),
                        Color(hex: 0xA78BFA, alpha: 0.22),
                        Color.clear
                    ]),
                    center: domeCenter,
                    startRadius: 6,
                    endRadius: 138
                )
                context.fill(Path(CGRect(origin: .zero, size: size)), with: glow)

                // Soft hanging festival paper lantern silhouettes along upper arc
                let lanterns: [(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat)] = [
                    (0.16, 0.25, 16, 21),
                    (0.32, 0.19, 13, 17),
                    (0.49, 0.26, 11, 15)
                ]
                var cord = Path()
                cord.move(to: CGPoint(x: 0, y: 12))
                cord.addQuadCurve(to: CGPoint(x: size.width * 0.58, y: 20), control: CGPoint(x: size.width * 0.30, y: 40))
                context.stroke(cord, with: .color(Color(hex: 0xDDD6FE, alpha: 0.22)), lineWidth: 1.0)
                for l in lanterns {
                    let lx = size.width * l.x
                    let ly = size.height * l.y
                    let haloRect = CGRect(x: lx - l.w * 1.3, y: ly - l.w * 1.3, width: l.w * 2.6, height: l.w * 2.6)
                    context.fill(
                        Path(ellipseIn: haloRect),
                        with: .radialGradient(
                            Gradient(colors: [Color(hex: 0xFCD34D, alpha: 0.34), .clear]),
                            center: CGPoint(x: lx, y: ly),
                            startRadius: 2,
                            endRadius: l.w * 1.3
                        )
                    )
                    let bodyRect = CGRect(x: lx - l.w * 0.5, y: ly - l.h * 0.5, width: l.w, height: l.h)
                    context.fill(Path(roundedRect: bodyRect, cornerRadius: l.w * 0.45), with: .color(Color(hex: 0xFBBF24, alpha: 0.72)))
                }

                // Veiled glass cloche arch resting on brass plinth
                let clocheRect = CGRect(x: domeCenter.x - 42, y: domeCenter.y - 44, width: 84, height: 84)
                context.fill(Path(roundedRect: clocheRect, cornerRadius: 42), with: .color(Color.white.opacity(0.08)))
                context.stroke(Path(roundedRect: clocheRect, cornerRadius: 42), with: .color(Color(hex: 0xEDE9FE, alpha: 0.42)), lineWidth: 1.6)
                context.fill(
                    Path(roundedRect: CGRect(x: domeCenter.x - 48, y: domeCenter.y + 34, width: 96, height: 10), cornerRadius: 5),
                    with: .linearGradient(
                        Gradient(colors: [Color(hex: 0xB45309), Color(hex: 0xFCD34D), Color(hex: 0x92400E)]),
                        startPoint: CGPoint(x: domeCenter.x - 48, y: 0),
                        endPoint: CGPoint(x: domeCenter.x + 48, y: 0)
                    )
                )

                // Golden star silhouette gleaming inside cloche
                var star = Path()
                let outerR: CGFloat = 20
                let innerR: CGFloat = 9
                for i in 0..<10 {
                    let angle = Double(i) * (.pi / 5.0) - (.pi / 2.0)
                    let r = i % 2 == 0 ? outerR : innerR
                    let pt = CGPoint(x: domeCenter.x + CGFloat(cos(angle)) * r, y: domeCenter.y - 2 + CGFloat(sin(angle)) * r)
                    if i == 0 {
                        star.move(to: pt)
                    } else {
                        star.addLine(to: pt)
                    }
                }
                star.closeSubpath()
                context.fill(star, with: .color(Color(hex: 0xFDE047)))

                // Twilight starlight bokeh flecks
                for (sx, sy, sr, sa) in [
                    (0.12, 0.46, 3.0, 0.40),
                    (0.27, 0.39, 2.2, 0.48),
                    (0.42, 0.44, 4.2, 0.24),
                    (0.58, 0.18, 2.6, 0.52),
                    (0.88, 0.28, 3.4, 0.36)
                ] as [(CGFloat, CGFloat, CGFloat, Double)] {
                    context.fill(
                        Path(ellipseIn: CGRect(x: size.width * sx - sr, y: size.height * sy - sr, width: sr * 2, height: sr * 2)),
                        with: .color(Color(hex: 0xFEF9C3, alpha: sa))
                    )
                }
            }

            StageFilmGrainOverlay(opacity: 0.036)
        }
    }
}

private struct BrainGymWatermark: View {
    let gameId: MinigameID
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let stroke = GraphicsContext.Shading.color(tint.opacity(0.32))
            let fill = GraphicsContext.Shading.color(tint.opacity(0.16))

            switch gameId {
            case .speedMatch:
                let back = CGRect(x: w * 0.16, y: h * 0.18, width: w * 0.44, height: h * 0.56)
                let front = CGRect(x: w * 0.36, y: h * 0.28, width: w * 0.44, height: h * 0.56)
                context.stroke(Path(roundedRect: back, cornerRadius: 7), with: stroke, lineWidth: 1.8)
                context.fill(Path(roundedRect: front, cornerRadius: 7), with: fill)
                context.stroke(Path(roundedRect: front, cornerRadius: 7), with: stroke, lineWidth: 1.8)

            case .memoryMatrix:
                let lit: Set<Int> = [0, 2, 4, 7]
                let gap: CGFloat = 4
                let cell = (min(w, h) * 0.72 - gap * 2) / 3.0
                let ox = w * 0.18
                let oy = h * 0.16
                for r in 0..<3 {
                    for c in 0..<3 {
                        let rect = CGRect(x: ox + CGFloat(c) * (cell + gap), y: oy + CGFloat(r) * (cell + gap), width: cell, height: cell)
                        let path = Path(roundedRect: rect, cornerRadius: 3.5)
                        if lit.contains(r * 3 + c) {
                            context.fill(path, with: stroke)
                        } else {
                            context.stroke(path, with: fill, lineWidth: 1.3)
                        }
                    }
                }

            case .lostInMigration:
                let pts: [(CGFloat, CGFloat, Bool)] = [
                    (0.50, 0.50, true),
                    (0.26, 0.30, false),
                    (0.74, 0.30, false),
                    (0.26, 0.70, false),
                    (0.74, 0.70, false)
                ]
                for (nx, ny, flip) in pts {
                    var chev = Path()
                    let px = w * nx
                    let py = h * ny
                    let dir: CGFloat = flip ? -1 : 1
                    chev.move(to: CGPoint(x: px - 6 * dir, y: py - 7))
                    chev.addLine(to: CGPoint(x: px + 6 * dir, y: py))
                    chev.addLine(to: CGPoint(x: px - 6 * dir, y: py + 7))
                    context.stroke(
                        chev,
                        with: flip ? GraphicsContext.Shading.color(tint.opacity(0.46)) : stroke,
                        style: StrokeStyle(lineWidth: flip ? 2.4 : 1.7, lineCap: .round, lineJoin: .round)
                    )
                }

            case .colorMatch:
                let top = CGRect(x: w * 0.18, y: h * 0.22, width: w * 0.64, height: h * 0.22)
                let bot = CGRect(x: w * 0.18, y: h * 0.56, width: w * 0.64, height: h * 0.22)
                context.stroke(Path(roundedRect: top, cornerRadius: 6), with: stroke, lineWidth: 1.8)
                context.fill(Path(roundedRect: bot, cornerRadius: 6), with: fill)
                context.stroke(Path(roundedRect: bot, cornerRadius: 6), with: stroke, lineWidth: 1.8)

            case .chalkboardChallenge:
                let left = CGRect(x: w * 0.14, y: h * 0.28, width: w * 0.28, height: h * 0.44)
                let right = CGRect(x: w * 0.58, y: h * 0.22, width: w * 0.28, height: h * 0.50)
                context.fill(Path(roundedRect: left, cornerRadius: 5), with: fill)
                context.stroke(Path(roundedRect: right, cornerRadius: 5), with: stroke, lineWidth: 1.8)

            case .ebbAndFlow:
                for i in 0..<2 {
                    var leaf = Path()
                    let cx = w * (i == 0 ? 0.42 : 0.64)
                    let cy = h * (i == 0 ? 0.36 : 0.64)
                    leaf.move(to: CGPoint(x: cx + 16, y: cy))
                    leaf.addQuadCurve(to: CGPoint(x: cx - 14, y: cy), control: CGPoint(x: cx, y: cy - 11))
                    leaf.addQuadCurve(to: CGPoint(x: cx + 16, y: cy), control: CGPoint(x: cx, y: cy + 11))
                    leaf.closeSubpath()
                    context.fill(leaf, with: fill)
                    context.stroke(leaf, with: stroke, lineWidth: 1.5)
                }

            case .echoPulse:
                let center = CGPoint(x: w * 0.5, y: h * 0.5)
                let maxR = min(w, h) * 0.40
                for (factor, width, isActive) in [
                    (1.0, 2.2, false),
                    (0.68, 2.6, true),
                    (0.36, 1.8, false)
                ] as [(CGFloat, CGFloat, Bool)] {
                    let r = maxR * factor
                    for q in 0..<4 {
                        let start = Angle.degrees(Double(q) * 90.0 + 12.0)
                        let end = Angle.degrees(Double(q + 1) * 90.0 - 12.0)
                        var arc = Path()
                        arc.addArc(center: center, radius: r, startAngle: start, endAngle: end, clockwise: false)
                        let shading = (isActive && q == 0)
                            ? GraphicsContext.Shading.color(tint.opacity(0.55))
                            : stroke
                        context.stroke(arc, with: shading, style: StrokeStyle(lineWidth: width, lineCap: .round))
                    }
                }
                context.fill(
                    Path(ellipseIn: CGRect(x: center.x - 4.5, y: center.y - 4.5, width: 9, height: 9)),
                    with: fill
                )

            default:
                break
            }
        }
    }
}

private struct NotebookCardBackground: View {
    var body: some View {
        ZStack {
            ArcadeTheme.paper
            Canvas { context, size in
                let step: CGFloat = 19
                var y: CGFloat = 22
                var rules = Path()
                while y < size.height {
                    rules.move(to: CGPoint(x: 0, y: y))
                    rules.addLine(to: CGPoint(x: size.width, y: y))
                    y += step
                }
                context.stroke(rules, with: .color(ArcadeTheme.paperRule), lineWidth: 0.9)

                var margin = Path()
                margin.move(to: CGPoint(x: 11, y: 0))
                margin.addLine(to: CGPoint(x: 11, y: size.height))
                context.stroke(margin, with: .color(ArcadeTheme.paperMargin), lineWidth: 1.0)
            }
        }
    }
}

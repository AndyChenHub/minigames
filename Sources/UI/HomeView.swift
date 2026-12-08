import SwiftUI

/// Main Minigames Hub with crystal-clear 3-way separation:
/// 1. Create a Room (Host local Wi-Fi party & pick any minigame)
/// 2. Join a Room (Scan nearby Wi-Fi rooms or enter 4-letter room code)
/// 3. Play Solo (Instant solo arcade & brain training matches across all 15 minigames)
public struct HomeView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var faceStore: FaceStore
    @ObservedObject var updater: GitHubUpdater
    @ObservedObject var p2p: P2PMultiplayerSession
    @ObservedObject private var brainSession: BrainSessionViewModel

    @State private var showFaceStudio = false
    @State private var showUpdater = false
    @State private var soundOn = true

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
        self._brainSession = ObservedObject(wrappedValue: appState.brainSession)
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                ArcadeTheme.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        topHeaderBar

                        if updater.isUpdateAvailable, let latest = updater.latestRelease {
                            updateAvailableBanner(version: latest.version)
                        }

                        if p2p.role != .idle && !p2p.roomCode.isEmpty {
                            activeRoomBanner
                        }

                        CharacterPickerStrip(selected: $p2p.localCharacter)

                        // SECTION 1 & 2: CLEAR MULTIPLAYER ROOM ACTIONS (CREATE A ROOM / JOIN A ROOM)
                        multiplayerRoomHubSection

                        // SECTION 3: CLEAR PLAY SOLO ARCADE SECTION
                        playSoloSectionHeader

                        featuredWantedCard

                        customFacesQuickCard

                        featuredTimberCard

                        featuredMathleticsCard

                        lumositySectionHeader

                        brainGameGrid(games: MinigameCatalog.lumosityGames, isBrainAgeStyle: false)

                        brainAgeSectionHeader

                        brainGameGrid(games: MinigameCatalog.brainAgeGames, isBrainAgeStyle: true)

                        architectureReadyCard
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 34)
                }
            }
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
            .fullScreenCover(item: $appState.activeGame) { game in
                switch game {
                case .wanted:
                    WantedGameView(viewModel: appState.wantedViewModel) {
                        appState.dismissGame()
                    }
                case .timber:
                    TimberGameView(viewModel: appState.timberViewModel) {
                        appState.dismissGame()
                    }
                case .mathletics:
                    MathleticsGameView(viewModel: appState.mathleticsViewModel) {
                        appState.dismissGame()
                    }
                case .speedMatch, .memoryMatrix, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow,
                     .lowToHigh, .headCount, .triangleMath, .connectMaze, .numberCruncher, .timeLapse:
                    BrainGameHostView(session: appState.brainSession) {
                        appState.dismissGame()
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            soundOn = ArcadeFeedback.shared.soundEnabled
        }
    }

    // MARK: - Top Brand & Controls Bar

    private var topHeaderBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("MINIGAMES")
                    .font(.system(size: 26, weight: .black, design: .rounded))
                    .tracking(1.0)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.white, ArcadeTheme.gold],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                Text("Zero-Lag Local Party Arcade")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(.white.opacity(0.62))
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("home.titleBlock")

            Spacer(minLength: 6)

            Button {
                soundOn.toggle()
                ArcadeFeedback.shared.soundEnabled = soundOn
                if soundOn { ArcadeFeedback.shared.playButtonTap() }
            } label: {
                Image(systemName: soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(ArcadeTheme.cardSurface, in: Circle())
                    .overlay(Circle().stroke(ArcadeTheme.cardBorder, lineWidth: 1))
            }
            .accessibilityIdentifier("home.soundButton")

            Button {
                showUpdater = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: updater.isUpdateAvailable ? "arrow.down.circle.fill" : "arrow.triangle.2.circlepath")
                        .font(.system(size: 13, weight: .bold))
                    Text("v\(updater.installedVersion)")
                        .font(.system(size: 12, weight: .black, design: .monospaced))
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(updater.isUpdateAvailable ? .black : .white)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    updater.isUpdateAvailable ? AnyShapeStyle(ArcadeTheme.gold) : AnyShapeStyle(ArcadeTheme.cardSurface),
                    in: Capsule()
                )
                .overlay(Capsule().stroke(ArcadeTheme.cardBorder, lineWidth: 1))
            }
            .accessibilityIdentifier("home.updateButton")
        }
    }

    private func updateAvailableBanner(version: String) -> some View {
        Button {
            ArcadeFeedback.shared.playButtonTap()
            if updater.usesInAppDownloadFlow {
                let alreadyCached = updater.downloadedIPAURL != nil && updater.downloadedVersion == updater.latestRelease?.version
                showUpdater = true
                if alreadyCached {
                    Task {
                        try? await Task.sleep(nanoseconds: 350_000_000)
                        updater.openDownloadedIPAInInstaller()
                    }
                } else if !updater.isDownloading {
                    updater.performOneTapUpdate()
                }
            } else {
                updater.performOneTapUpdate()
            }
        } label: {
            HStack(spacing: 12) {
                if updater.isDownloading {
                    ProgressView().tint(.black)
                } else {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 22, weight: .black))
                        .foregroundStyle(.black)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(updater.isDownloading ? "Downloading v\(version)…" : "Update v\(version) Ready")
                        .font(.system(size: 15, weight: .black, design: .rounded))
                        .foregroundStyle(.black)
                    Text(updater.isDownloading
                         ? "\(Int((updater.downloadProgress * 100.0).rounded()))% • Tap to view"
                         : "Tap to download & install")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.black.opacity(0.75))
                }
                Spacer()
                Text(updater.isDownloading ? "\(Int((updater.downloadProgress * 100.0).rounded()))%" : "UPDATE")
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.85), in: Capsule())
            }
            .padding(14)
            .background(ArcadeTheme.goldButtonGradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .accessibilityIdentifier("home.updateNowBanner")
    }

    private var activeRoomBanner: some View {
        Button {
            ArcadeFeedback.shared.playButtonTap()
            appState.openActiveRoom()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 20, weight: .black))
                    .foregroundStyle(ArcadeTheme.mint)
                VStack(alignment: .leading, spacing: 1) {
                    Text("ACTIVE ROOM \(p2p.roomCode)")
                        .font(.system(size: 13, weight: .black, design: .monospaced))
                        .foregroundStyle(ArcadeTheme.mint)
                    Text("\(p2p.players.count) player\(p2p.players.count == 1 ? "" : "s") connected • Tap to return")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .black))
                    .foregroundStyle(ArcadeTheme.mint)
            }
            .padding(14)
            .background(ArcadeTheme.mint.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(ArcadeTheme.mint.opacity(0.55), lineWidth: 1.5))
        }
        .accessibilityIdentifier("home.activeRoomBanner")
    }

    // MARK: - Clear Multiplayer Separation: Create a Room & Join a Room

    private var multiplayerRoomHubSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("MULTIPLAYER ROOMS", systemImage: "person.2.wave.2.fill")
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .tracking(1.4)
                    .foregroundStyle(ArcadeTheme.mint)
                Spacer()
                Text("2–8 PLAYERS")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.08), in: Capsule())
            }

            // 1. CREATE A ROOM (HOST)
            Button {
                ArcadeFeedback.shared.playButtonTap()
                appState.openCreateRoom()
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 26, weight: .black))
                        .foregroundStyle(.black)
                        .frame(width: 48, height: 48)
                        .background(Color.white.opacity(0.35), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Create a Room")
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundStyle(.black)
                            .lineLimit(1)
                        Text("Host a 4-letter party room & choose any minigame")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(.black.opacity(0.75))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .black))
                        .foregroundStyle(.black.opacity(0.70))
                }
                .padding(14)
                .background(ArcadeTheme.goldButtonGradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .accessibilityIdentifier("home.createRoomButton")

            // 2. JOIN A ROOM (CLIENT)
            Button {
                ArcadeFeedback.shared.playButtonTap()
                appState.openJoinRoom()
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "wifi")
                        .font(.system(size: 22, weight: .black))
                        .foregroundStyle(ArcadeTheme.sky)
                        .frame(width: 48, height: 48)
                        .background(ArcadeTheme.sky.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Join a Room")
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("Find nearby Wi-Fi rooms or enter a 4-letter code")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(ArcadeTheme.sky)
                }
                .padding(14)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(ArcadeTheme.sky.opacity(0.45), lineWidth: 1.5))
            }
            .accessibilityIdentifier("home.joinRoomButton")
        }
        .padding(16)
        .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(ArcadeTheme.mint.opacity(0.28), lineWidth: 1))
    }

    // MARK: - Clear Play Solo Section Header

    private var playSoloSectionHeader: some View {
        HStack {
            Label("PLAY SOLO", systemImage: "gamecontroller.fill")
                .font(.system(size: 12, weight: .black, design: .rounded))
                .tracking(1.4)
                .foregroundStyle(ArcadeTheme.gold)
            Spacer()
            Text("INSTANT 1-PLAYER")
                .font(.system(size: 10, weight: .black, design: .monospaced))
                .foregroundStyle(.white.opacity(0.6))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.white.opacity(0.08), in: Capsule())
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.playSoloHeader")
    }

    // MARK: - Solo WANTED! Card

    private var featuredWantedCard: some View {
        VStack(spacing: 14) {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.98, green: 0.74, blue: 0.22),
                        Color(red: 0.88, green: 0.44, blue: 0.14)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                VStack(spacing: 8) {
                    HStack {
                        Text("★ MINIGAME #1 ★")
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .tracking(1.6)
                            .foregroundStyle(Color(red: 0.20, green: 0.08, blue: 0.02))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.35), in: Capsule())
                        Spacer()
                        Label("SOLO", systemImage: "person.fill")
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.35), in: Capsule())
                    }

                    Text("WANTED!")
                        .font(.system(size: 34, weight: .black, design: .rounded))
                        .tracking(2)
                        .foregroundStyle(Color(red: 0.14, green: 0.05, blue: 0.01))

                    HStack(spacing: 8) {
                        ForEach(Array(faceStore.activeLocalDeck.prefix(5))) { face in
                            Image(uiImage: faceStore.image(for: face))
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(width: 44, height: 44)
                                .padding(3)
                                .background(Color.black.opacity(0.88), in: Circle())
                                .overlay(Circle().stroke(Color(red: 0.24, green: 0.10, blue: 0.02), lineWidth: 2))
                                .shadow(color: .black.opacity(0.30), radius: 4, y: 2)
                        }
                    }

                    Text("Spot the wanted face in cluttered stationary piles & calm lanes. Fastest tap wins!")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.16, green: 0.07, blue: 0.01).opacity(0.88))
                        .multilineTextAlignment(.center)
                }
                .padding(16)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            Button {
                ArcadeFeedback.shared.playButtonTap()
                appState.launchSoloWanted()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "play.fill")
                    Text("Play Solo — Wanted!")
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer()
                    if appState.wantedViewModel.soloHighScore > 0 {
                        Text("HI \(appState.wantedViewModel.soloHighScore)")
                            .font(.system(size: 12, weight: .black, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.22), in: Capsule())
                    }
                }
                .font(.system(size: 16, weight: .black, design: .rounded))
                .foregroundStyle(.black)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(ArcadeTheme.goldButtonGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .accessibilityIdentifier("home.soloButton")
        }
        .padding(16)
        .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(ArcadeTheme.cardBorder, lineWidth: 1))
    }

    // MARK: - Custom Face Studio Quick Entry

    private var customFacesQuickCard: some View {
        Button {
            ArcadeFeedback.shared.playButtonTap()
            showFaceStudio = true
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(ArcadeTheme.coral.opacity(0.20))
                        .frame(width: 50, height: 50)
                    Image(systemName: "face.smiling.inverse")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(ArcadeTheme.coral)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Custom Faces Studio")
                        .font(.system(size: 16, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                    let customCount = faceStore.customFaces.filter(\.isEnabled).count
                    Text(
                        customCount >= 2
                            ? "\(customCount) auto-cropped faces active in Wanted!"
                            : "Upload photos — Vision auto-crops & matches face sizes"
                    )
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.leading)
                }

                Spacer()

                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(ArcadeTheme.gold)
            }
            .padding(14)
            .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(ArcadeTheme.coral.opacity(0.35), lineWidth: 1.5))
        }
        .accessibilityIdentifier("home.faceStudioButton")
    }

    // MARK: - Solo TIMBER! Card

    private var featuredTimberCard: some View {
        soloGameCard(
            badge: "★ MINIGAME #2 ★",
            title: "TIMBER!",
            emojiLead: "🪓",
            emojiTrail: "🌲",
            summary: "Chop an endless tree with a branch at every chop! Tap the safe side opposite each branch or take a 0.5s bonk penalty!",
            gradient: [Color(red: 0.16, green: 0.72, blue: 0.44), Color(red: 0.08, green: 0.36, blue: 0.24)],
            accentColor: ArcadeTheme.mint,
            soloTitle: "Play Solo — Timber!",
            soloBadge: appState.timberViewModel.soloBestChops > 0 ? "BEST \(appState.timberViewModel.soloBestChops)" : nil,
            soloId: "home.timberSoloButton",
            onSolo: { appState.launchSoloTimber() }
        )
    }

    // MARK: - Solo MATHLETICS Card

    private var featuredMathleticsCard: some View {
        soloGameCard(
            badge: "★ MINIGAME #3 ★",
            title: "MATHLETICS",
            emojiLead: "🧮",
            emojiTrail: "⏱️",
            summary: "Solve rapid-fire arithmetic like 2+23 and 4×10 on the 0ms number pad in 60 seconds!",
            gradient: [Color(red: 0.22, green: 0.72, blue: 1.00), Color(red: 0.06, green: 0.42, blue: 0.86)],
            accentColor: Color(red: 0.36, green: 0.84, blue: 1.00),
            soloTitle: "Play Solo — Mathletics",
            soloBadge: appState.mathleticsViewModel.soloBestScore > 0 ? "BEST \(appState.mathleticsViewModel.soloBestScore)" : nil,
            soloId: "home.mathleticsSoloButton",
            onSolo: { appState.launchSoloMathletics() }
        )
    }

    // MARK: - Shared Solo Minigame Card Template

    private func soloGameCard(
        badge: String,
        title: String,
        emojiLead: String,
        emojiTrail: String,
        summary: String,
        gradient: [Color],
        accentColor: Color,
        soloTitle: String,
        soloBadge: String?,
        soloId: String,
        onSolo: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 14) {
            ZStack {
                LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing)

                VStack(spacing: 9) {
                    HStack {
                        Text(badge)
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .tracking(1.6)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.32), in: Capsule())
                        Spacer()
                        Label("SOLO", systemImage: "person.fill")
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.32), in: Capsule())
                    }

                    HStack(spacing: 8) {
                        Text(emojiLead)
                            .font(.system(size: 26))
                        Text(title)
                            .font(.system(size: 26, weight: .black, design: .rounded))
                            .tracking(1.2)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(emojiTrail)
                            .font(.system(size: 26))
                    }

                    Text(summary)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                        .multilineTextAlignment(.center)
                }
                .padding(16)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            Button {
                ArcadeFeedback.shared.playButtonTap()
                onSolo()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "play.fill")
                    Text(soloTitle)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    Spacer()
                    if let soloBadge {
                        Text(soloBadge)
                            .font(.system(size: 12, weight: .black, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.22), in: Capsule())
                    }
                }
                .font(.system(size: 16, weight: .black, design: .rounded))
                .foregroundStyle(.black)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(
                    LinearGradient(colors: [.white.opacity(0.94), accentColor], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }
            .accessibilityIdentifier(soloId)
        }
        .padding(16)
        .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(accentColor.opacity(0.28), lineWidth: 1))
    }

    // MARK: - Lumosity Brain Gym & DS Brain Age Sections

    private var lumositySectionHeader: some View {
        HStack {
            Label("LUMOSITY BRAIN GYM", systemImage: "brain.head.profile")
                .font(.system(size: 12, weight: .black, design: .rounded))
                .tracking(1.3)
                .foregroundStyle(Color(hex: 0x2DD4BF))
            Spacer()
            Text("6 GAMES")
                .font(.system(size: 10, weight: .black, design: .monospaced))
                .foregroundStyle(.white.opacity(0.62))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.white.opacity(0.08), in: Capsule())
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.lumosityHeader")
    }

    private var brainAgeSectionHeader: some View {
        HStack {
            Label("DS BRAIN AGE CLASSICS", systemImage: "book.closed.fill")
                .font(.system(size: 12, weight: .black, design: .rounded))
                .tracking(1.3)
                .foregroundStyle(Color(hex: 0xF59E0B))
            Spacer()
            Text("AGE 20–80")
                .font(.system(size: 10, weight: .black, design: .monospaced))
                .foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.68))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color(red: 0.84, green: 0.16, blue: 0.16).opacity(0.28), in: Capsule())
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.brainAgeHeader")
    }

    private func brainGameGrid(games: [MinigameDefinition], isBrainAgeStyle: Bool) -> some View {
        let pairIndices = stride(from: 0, to: games.count, by: 2).map { $0 }
        return VStack(spacing: 12) {
            ForEach(pairIndices, id: \.self) { startIdx in
                HStack(spacing: 12) {
                    compactBrainCard(def: games[startIdx], isBrainAgeStyle: isBrainAgeStyle)
                    if startIdx + 1 < games.count {
                        compactBrainCard(def: games[startIdx + 1], isBrainAgeStyle: isBrainAgeStyle)
                    } else {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func compactBrainCard(def: MinigameDefinition, isBrainAgeStyle: Bool) -> some View {
        let primary = Color(hex: def.primaryHex)
        let secondary = Color(hex: def.secondaryHex)
        let bestScore = brainSession.bestScore(for: def.id)
        let bestAge = brainSession.bestBrainAge(for: def.id)

        return Button {
            ArcadeFeedback.shared.playButtonTap()
            appState.launchSoloBrainGame(def.id)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: def.systemImage)
                        .font(.system(size: 14, weight: .black))
                        .foregroundStyle(isBrainAgeStyle ? .white : .black)
                        .frame(width: 28, height: 28)
                        .background(primary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    Spacer(minLength: 2)

                    Text(def.skillTag)
                        .font(.system(size: 8.5, weight: .black, design: .rounded))
                        .tracking(0.6)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(isBrainAgeStyle ? secondary : primary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            (isBrainAgeStyle ? primary.opacity(0.16) : Color.white.opacity(0.10)),
                            in: Capsule()
                        )
                }

                Text(def.title)
                    .font(.system(size: 14, weight: .black, design: .rounded))
                    .foregroundStyle(isBrainAgeStyle ? Color(red: 0.14, green: 0.14, blue: 0.18) : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)

                Text(def.subtitle)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(isBrainAgeStyle ? Color(red: 0.30, green: 0.30, blue: 0.35) : .white.opacity(0.76))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 2)

                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10, weight: .black))
                    Text("PLAY")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                    Spacer(minLength: 2)
                    if isBrainAgeStyle, let age = bestAge {
                        Text("AGE \(age)")
                            .font(.system(size: 9.5, weight: .black, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color(red: 0.84, green: 0.16, blue: 0.16), in: Capsule())
                    } else if bestScore > 0 {
                        Text("\(bestScore)")
                            .font(.system(size: 9.5, weight: .black, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.22), in: Capsule())
                    } else if def.id.usesLives {
                        HStack(spacing: 2) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 8.5, weight: .black))
                            Text("\(def.id.defaultLivesCount)")
                                .font(.system(size: 9.5, weight: .black, design: .monospaced))
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.18), in: Capsule())
                    }
                }
                .foregroundStyle(isBrainAgeStyle ? .white : .black)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    LinearGradient(
                        colors: isBrainAgeStyle ? [primary, secondary] : [.white.opacity(0.92), primary],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                )
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .frame(height: 152)
            .background(
                isBrainAgeStyle
                    ? AnyShapeStyle(Color(red: 0.97, green: 0.95, blue: 0.89))
                    : AnyShapeStyle(
                        LinearGradient(
                            colors: [secondary.opacity(0.46), Color(red: 0.08, green: 0.09, blue: 0.16)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    ),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(primary.opacity(isBrainAgeStyle ? 0.55 : 0.42), lineWidth: 1.4)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.\(def.id.rawValue)SoloButton")
    }

    // MARK: - Footer Info Card

    private var architectureReadyCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.grid.2x2.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(ArcadeTheme.sky)
                .frame(width: 42, height: 42)
                .background(ArcadeTheme.sky.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text("15 Minigames • Host-Synced P2P")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("3 arcade games, 6 Lumosity-style games, and 6 DS Brain Age classics — solo or local Wi-Fi.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
        }
        .padding(14)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }
}

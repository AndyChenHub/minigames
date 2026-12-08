import SwiftUI

/// Main Minigames hub styled as a tactile portable party console with three distinct material worlds:
/// 1. Arcade classics (full-bleed illustrated cartridges with bespoke Canvas artwork)
/// 2. Brain gym (matte jewel studio tiles with mini mechanic diagrams)
/// 3. Brain Age (warm ruled stationery notebook cards with serif titles and red hanko stamps)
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
                ConsoleBackdropView()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        topHeaderBar

                        if updater.isUpdateAvailable, let latest = updater.latestRelease {
                            updateAvailableBanner(version: latest.version)
                        }

                        if p2p.role != .idle && !p2p.roomCode.isEmpty {
                            activeRoomBanner
                        }

                        CharacterPickerStrip(selected: $p2p.localCharacter)

                        multiplayerControlDeck

                        playSoloSectionHeader
                            .padding(.top, 4)

                        wantedCartridge

                        customFacesStrip

                        timberCartridge

                        mathleticsCartridge

                        lumositySectionHeader
                            .padding(.top, 10)

                        brainGymGrid(games: MinigameCatalog.lumosityGames)

                        brainAgeSectionHeader
                            .padding(.top, 10)

                        brainAgeGrid(games: MinigameCatalog.brainAgeGames)

                        colophonFooter
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 36)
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

    // MARK: - Top Brand & Utility Bar

    private var topHeaderBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                consoleMark

                VStack(alignment: .leading, spacing: 0) {
                    Text("Minigames")
                        .font(.system(size: 25, weight: .black, design: .rounded))
                        .tracking(-0.5)
                        .foregroundStyle(ArcadeTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                    Text("Party & brain games")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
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
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(soundOn ? ArcadeTheme.textPrimary : ArcadeTheme.textTertiary)
                    .frame(width: 40, height: 40)
                    .background(ArcadeTheme.surfaceRaised, in: Circle())
                    .overlay(Circle().strokeBorder(ArcadeTheme.cardBorder, lineWidth: 1.1))
            }
            .buttonStyle(CartridgePressStyle(depth: 1.5))
            .accessibilityLabel(soundOn ? "Mute sound" : "Unmute sound")
            .accessibilityIdentifier("home.soundButton")

            Button {
                ArcadeFeedback.shared.playButtonTap()
                showUpdater = true
            } label: {
                HStack(spacing: 5) {
                    if updater.isUpdateAvailable {
                        Circle()
                            .fill(ArcadeTheme.inkOnGold)
                            .frame(width: 6, height: 6)
                    } else {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 12, weight: .bold))
                    }
                    Text("v\(updater.installedVersion)")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(updater.isUpdateAvailable ? ArcadeTheme.inkOnGold : ArcadeTheme.textPrimary)
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(
                    updater.isUpdateAvailable
                        ? AnyShapeStyle(ArcadeTheme.goldButtonGradient)
                        : AnyShapeStyle(ArcadeTheme.surfaceRaised),
                    in: Capsule()
                )
                .overlay(
                    Capsule().strokeBorder(
                        updater.isUpdateAvailable ? Color.white.opacity(0.35) : ArcadeTheme.cardBorder,
                        lineWidth: 1.1
                    )
                )
            }
            .buttonStyle(CartridgePressStyle(depth: 1.5))
            .accessibilityLabel(updater.isUpdateAvailable ? "Update available, version \(updater.installedVersion)" : "App updates, version \(updater.installedVersion)")
            .accessibilityIdentifier("home.updateButton")
        }
    }

    /// Signature 2×2 physical cartridge-pip emblem in the header.
    private var consoleMark: some View {
        VStack(spacing: 3) {
            HStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(ArcadeTheme.gold)
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(ArcadeTheme.coral)
            }
            HStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(ArcadeTheme.mint)
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(ArcadeTheme.sky)
            }
        }
        .frame(width: 28, height: 28)
        .padding(5)
        .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
        )
    }

    // MARK: - Conditional Status Banners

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
                    ProgressView().tint(ArcadeTheme.inkOnGold)
                } else {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(ArcadeTheme.inkOnGold)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(updater.isDownloading ? "Downloading v\(version)…" : "Version \(version) is ready")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(ArcadeTheme.inkOnGold)
                    Text(updater.isDownloading
                         ? "\(Int((updater.downloadProgress * 100.0).rounded()))% downloaded"
                         : "Download and open installer")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(ArcadeTheme.inkOnGold.opacity(0.76))
                }

                Spacer(minLength: 4)

                Text(updater.isDownloading ? "\(Int((updater.downloadProgress * 100.0).rounded()))%" : "Update")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(ArcadeTheme.inkOnGold.opacity(0.86), in: Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .buttonStyle(
            TactileKeycapStyle(
                fill: ArcadeTheme.goldButtonGradient,
                lipColor: ArcadeTheme.goldLip,
                cornerRadius: 17,
                lipHeight: 3.5
            )
        )
        .accessibilityIdentifier("home.updateNowBanner")
    }

    private var activeRoomBanner: some View {
        Button {
            ArcadeFeedback.shared.playButtonTap()
            appState.openActiveRoom()
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(ArcadeTheme.mint)
                    .frame(width: 9, height: 9)
                    .shadow(color: ArcadeTheme.mint.opacity(0.8), radius: 4)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Room \(p2p.roomCode) is active")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                    Text("\(p2p.players.count) player\(p2p.players.count == 1 ? "" : "s") connected — tap to return")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textSecondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(ArcadeTheme.mint)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color(hex: 0x13302B), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(ArcadeTheme.mint.opacity(0.55), lineWidth: 1.3)
            )
        }
        .buttonStyle(CartridgePressStyle(depth: 2))
        .accessibilityIdentifier("home.activeRoomBanner")
    }

    // MARK: - Side-by-Side Multiplayer Tactile Control Deck

    private var multiplayerControlDeck: some View {
        HStack(spacing: 12) {
            Button {
                ArcadeFeedback.shared.playButtonTap()
                appState.openCreateRoom()
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(ArcadeTheme.inkOnGold)
                            .frame(width: 34, height: 34)
                            .background(Color.white.opacity(0.32), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .black))
                            .foregroundStyle(ArcadeTheme.inkOnGold.opacity(0.55))
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Create a room")
                            .font(.system(size: 15, weight: .black, design: .rounded))
                            .foregroundStyle(ArcadeTheme.inkOnGold)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        Text("Host for 2–8 players")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(ArcadeTheme.inkOnGold.opacity(0.72))
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                    }
                }
                .padding(13)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(
                TactileKeycapStyle(
                    fill: ArcadeTheme.goldButtonGradient,
                    lipColor: ArcadeTheme.goldLip,
                    cornerRadius: 19,
                    lipHeight: 4,
                    topRimOpacity: 0.45
                )
            )
            .accessibilityIdentifier("home.createRoomButton")

            Button {
                ArcadeFeedback.shared.playButtonTap()
                appState.openJoinRoom()
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "wifi")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(ArcadeTheme.sky)
                            .frame(width: 34, height: 34)
                            .background(ArcadeTheme.sky.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(ArcadeTheme.sky.opacity(0.80))
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Join a room")
                            .font(.system(size: 15, weight: .black, design: .rounded))
                            .foregroundStyle(ArcadeTheme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        Text("Nearby or room code")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(ArcadeTheme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                    }
                }
                .padding(13)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(
                TactileKeycapStyle(
                    fill: LinearGradient(
                        colors: [Color(hex: 0x243A5E), Color(hex: 0x1A2C4A)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lipColor: Color(hex: 0x0C1628),
                    cornerRadius: 19,
                    lipHeight: 4,
                    topRimOpacity: 0.22
                )
            )
            .accessibilityIdentifier("home.joinRoomButton")
        }
    }

    // MARK: - Section 1: Arcade Classics (Illustrated Full-Bleed Cartridges)

    private var playSoloSectionHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Arcade classics")
                .font(.system(size: 20, weight: .black, design: .rounded))
                .tracking(-0.3)
                .foregroundStyle(ArcadeTheme.textPrimary)
            Spacer()
            Text("Solo or party")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(ArcadeTheme.textTertiary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.playSoloHeader")
    }

    private var wantedCartridge: some View {
        let best = appState.wantedViewModel.soloHighScore
        let previewFaces = Array(faceStore.activeLocalDeck.prefix(5))

        return VStack(spacing: 0) {
            // Illustrated Key Art Cover
            ZStack {
                WantedCartridgeArt()

                VStack(spacing: 10) {
                    HStack {
                        Text("WANTED!")
                            .font(.system(size: 28, weight: .black, design: .rounded))
                            .tracking(0.8)
                            .foregroundStyle(Color(hex: 0x261103))
                            .shadow(color: Color.white.opacity(0.32), radius: 0, y: 1)
                        Spacer()
                        cartridgeTag("Timed", textColor: Color(hex: 0x2B1404), bg: Color.white.opacity(0.36))
                    }

                    // Staggered live face lineup with featured center spotlight frame
                    HStack(spacing: 8) {
                        ForEach(Array(previewFaces.enumerated()), id: \.element.id) { idx, face in
                            let isCenter = (idx == previewFaces.count / 2)
                            let size: CGFloat = isCenter ? 52 : 41
                            Image(uiImage: faceStore.image(for: face))
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(width: size, height: size)
                                .padding(isCenter ? 4 : 3)
                                .background(Color(hex: 0x160C04), in: Circle())
                                .overlay(
                                    Circle().stroke(
                                        isCenter ? Color.white : Color(hex: 0x3D1C04),
                                        lineWidth: isCenter ? 2.6 : 1.8
                                    )
                                )
                                .shadow(color: Color.black.opacity(isCenter ? 0.38 : 0.24), radius: isCenter ? 7 : 3, y: 3)
                                .offset(y: isCenter ? -3 : (idx % 2 == 0 ? 3 : 0))
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .frame(height: 138)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture {
                ArcadeFeedback.shared.playButtonTap()
                appState.launchSoloWanted()
            }

            // Integrated Matte Footer Bar
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Spot the target face")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                        .lineLimit(1)
                    if best > 0 {
                        Text("Best score \(best)")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(ArcadeTheme.gold)
                            .lineLimit(1)
                    } else {
                        Text("Scan cluttered crowds and moving lanes")
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(ArcadeTheme.textSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    appState.launchSoloWanted()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 11, weight: .black))
                        Text("Play")
                            .font(.system(size: 14, weight: .black, design: .rounded))
                    }
                    .foregroundStyle(ArcadeTheme.inkOnGold)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                }
                .buttonStyle(
                    TactileKeycapStyle(
                        fill: ArcadeTheme.goldButtonGradient,
                        lipColor: ArcadeTheme.goldLip,
                        cornerRadius: 12,
                        lipHeight: 3
                    )
                )
                .accessibilityLabel("Play Wanted solo")
                .accessibilityIdentifier("home.soloButton")
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .background(ArcadeTheme.surfaceRaised)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(hex: 0x09101F))
                .offset(y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1.1)
        )
        .padding(.bottom, 4)
    }

    /// Compact inline utility strip attached visually under Wanted! for adding friends' photos.
    private var customFacesStrip: some View {
        let customCount = faceStore.customFaces.filter(\.isEnabled).count
        let miniFaces = Array(faceStore.activeLocalDeck.prefix(3))

        return Button {
            ArcadeFeedback.shared.playButtonTap()
            showFaceStudio = true
        } label: {
            HStack(spacing: 11) {
                HStack(spacing: -10) {
                    ForEach(miniFaces) { face in
                        Image(uiImage: faceStore.image(for: face))
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 28, height: 28)
                            .padding(2)
                            .background(ArcadeTheme.surfaceWell, in: Circle())
                            .overlay(Circle().stroke(ArcadeTheme.surfaceRaised, lineWidth: 2))
                    }
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Custom faces")
                        .font(.system(size: 13.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                    Text(
                        customCount >= 2
                            ? "\(customCount) custom faces active in Wanted!"
                            : "Add photos of friends or pets to Wanted!"
                    )
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                    .lineLimit(1)
                }

                Spacer(minLength: 4)

                Text(customCount >= 2 ? "Edit" : "Add")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(ArcadeTheme.coral)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(ArcadeTheme.coral.opacity(0.16), in: Capsule())
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .consolePanel(cornerRadius: 16, fill: Color(hex: 0x16243D), borderColor: ArcadeTheme.coral.opacity(0.28))
        }
        .buttonStyle(CartridgePressStyle(depth: 1.5))
        .accessibilityIdentifier("home.faceStudioButton")
    }

    private var timberCartridge: some View {
        let best = appState.timberViewModel.soloBestChops
        return arcadeCartridge(
            title: "Timber!",
            ruleTag: "30s",
            tagline: "Chop around every branch",
            detail: best > 0 ? "Best \(best) chops" : "Tap left or right opposite each limb",
            detailColor: best > 0 ? ArcadeTheme.mint : ArcadeTheme.textSecondary,
            buttonFill: LinearGradient(
                colors: [Color(hex: 0x4CE892), Color(hex: 0x20B866)],
                startPoint: .top,
                endPoint: .bottom
            ),
            buttonLip: ArcadeTheme.mintLip,
            buttonId: "home.timberSoloButton",
            accessibilityLabel: "Play Timber solo",
            onPlay: { appState.launchSoloTimber() },
            artwork: { TimberCartridgeArt() }
        )
    }

    private var mathleticsCartridge: some View {
        let best = appState.mathleticsViewModel.soloBestScore
        return arcadeCartridge(
            title: "Mathletics",
            ruleTag: "60s",
            tagline: "Mental math race",
            detail: best > 0 ? "Best \(best) solved" : "Quick arithmetic on a touch keypad",
            detailColor: best > 0 ? ArcadeTheme.sky : ArcadeTheme.textSecondary,
            buttonFill: ArcadeTheme.skyButtonGradient,
            buttonLip: ArcadeTheme.skyLip,
            buttonId: "home.mathleticsSoloButton",
            accessibilityLabel: "Play Mathletics solo",
            onPlay: { appState.launchSoloMathletics() },
            artwork: { MathleticsCartridgeArt() }
        )
    }

    private func arcadeCartridge<Artwork: View>(
        title: String,
        ruleTag: String,
        tagline: String,
        detail: String,
        detailColor: Color,
        buttonFill: LinearGradient,
        buttonLip: Color,
        buttonId: String,
        accessibilityLabel: String,
        onPlay: @escaping () -> Void,
        @ViewBuilder artwork: () -> Artwork
    ) -> some View {
        VStack(spacing: 0) {
            ZStack(alignment: .leading) {
                artwork()

                VStack(alignment: .leading, spacing: 6) {
                    cartridgeTag(ruleTag, textColor: .white, bg: Color.black.opacity(0.30))
                    Spacer()
                    Text(title)
                        .font(.system(size: 27, weight: .black, design: .rounded))
                        .tracking(-0.4)
                        .foregroundStyle(.white)
                        .shadow(color: Color.black.opacity(0.28), radius: 4, y: 2)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .frame(height: 108)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture {
                ArcadeFeedback.shared.playButtonTap()
                onPlay()
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tagline)
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                        .lineLimit(1)
                    Text(detail)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(detailColor)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    onPlay()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 11, weight: .black))
                        Text("Play")
                            .font(.system(size: 14, weight: .black, design: .rounded))
                    }
                    .foregroundStyle(Color(hex: 0x041A12))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                }
                .buttonStyle(
                    TactileKeycapStyle(
                        fill: buttonFill,
                        lipColor: buttonLip,
                        cornerRadius: 12,
                        lipHeight: 3
                    )
                )
                .accessibilityLabel(accessibilityLabel)
                .accessibilityIdentifier(buttonId)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .background(ArcadeTheme.surfaceRaised)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(hex: 0x09101F))
                .offset(y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1.1)
        )
        .padding(.bottom, 4)
    }

    private func cartridgeTag(_ text: String, textColor: Color, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(textColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(bg, in: Capsule())
    }

    // MARK: - Section 2: Brain Gym (Matte Jewel Studio Tiles)

    private var lumositySectionHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Brain gym")
                    .font(.system(size: 20, weight: .black, design: .rounded))
                    .tracking(-0.3)
                    .foregroundStyle(ArcadeTheme.textPrimary)
                Text("Speed, memory, and focus")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textSecondary)
            }
            Spacer()
            Text("6 games")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(hex: 0x5EEAD4))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.lumosityHeader")
    }

    private func brainGymGrid(games: [MinigameDefinition]) -> some View {
        let pairIndices = stride(from: 0, to: games.count, by: 2).map { $0 }
        return VStack(spacing: 12) {
            ForEach(pairIndices, id: \.self) { startIdx in
                HStack(spacing: 12) {
                    brainGymTile(def: games[startIdx])
                    if startIdx + 1 < games.count {
                        brainGymTile(def: games[startIdx + 1])
                    } else {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func brainGymTile(def: MinigameDefinition) -> some View {
        let primary = Color(hex: def.primaryHex)
        let secondary = Color(hex: def.secondaryHex)
        let bestScore = brainSession.bestScore(for: def.id)

        return Button {
            ArcadeFeedback.shared.playButtonTap()
            appState.launchSoloBrainGame(def.id)
        } label: {
            ZStack(alignment: .topTrailing) {
                BrainGymWatermark(gameId: def.id, tint: primary)
                    .frame(width: 78, height: 78)
                    .padding(.top, 20)
                    .padding(.trailing, 4)
                    .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center) {
                        Image(systemName: def.systemImage)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(primary.opacity(0.28), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(primary.opacity(0.65), lineWidth: 1)
                            )

                        Spacer(minLength: 4)

                        rulePill(for: def.id, isPaper: false)
                    }

                    Spacer(minLength: 10)

                    Text(displayTitle(for: def))
                        .font(.system(size: 15.5, weight: .black, design: .rounded))
                        .tracking(-0.2)
                        .foregroundStyle(ArcadeTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)

                    Text(conciseSubtitle(for: def.id))
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(.top, 2)

                    Spacer(minLength: 8)

                    HStack(spacing: 4) {
                        if bestScore > 0 {
                            Text("Best \(bestScore)")
                                .font(.system(size: 11, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(primary)
                        } else {
                            Text(skillLabel(for: def.id))
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(primary.opacity(0.92))
                        }

                        Spacer()

                        Image(systemName: "play.fill")
                            .font(.system(size: 9, weight: .black))
                            .foregroundStyle(ArcadeTheme.inkColor(onHex: def.primaryHex))
                            .frame(width: 24, height: 24)
                            .background(primary, in: Circle())
                    }
                }
                .padding(13)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 150)
            .background(
                ZStack {
                    Color(hex: 0x14223B)
                    LinearGradient(
                        colors: [secondary.opacity(0.36), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .fill(Color(hex: 0x09101F))
                    .offset(y: 3)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [primary.opacity(0.50), Color.white.opacity(0.08)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.1
                    )
            )
            .padding(.bottom, 3)
        }
        .buttonStyle(CartridgePressStyle(depth: 3))
        .accessibilityLabel("Play \(displayTitle(for: def)), \(def.id.usesLives ? "3 lives, no timer" : "timed")")
        .accessibilityIdentifier("home.\(def.id.rawValue)SoloButton")
    }

    // MARK: - Section 3: DS Brain Age (Ruled Stationery Notebook Cards)

    private var brainAgeSectionHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Brain Age")
                    .font(.system(size: 22, weight: .bold, design: .serif))
                    .foregroundStyle(ArcadeTheme.paper)
                Text("Classic notebook training drills")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textSecondary)
            }
            Spacer()
            Text("Rated 20–80")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color(hex: 0xFFCCC7))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(ArcadeTheme.stampRed.opacity(0.32), in: Capsule())
                .overlay(Capsule().strokeBorder(ArcadeTheme.stampRed.opacity(0.55), lineWidth: 1))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.brainAgeHeader")
    }

    private func brainAgeGrid(games: [MinigameDefinition]) -> some View {
        let pairIndices = stride(from: 0, to: games.count, by: 2).map { $0 }
        return VStack(spacing: 12) {
            ForEach(pairIndices, id: \.self) { startIdx in
                HStack(spacing: 12) {
                    brainAgeNotebookCard(def: games[startIdx])
                    if startIdx + 1 < games.count {
                        brainAgeNotebookCard(def: games[startIdx + 1])
                    } else {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func brainAgeNotebookCard(def: MinigameDefinition) -> some View {
        let primary = Color(hex: def.primaryHex)
        let secondary = Color(hex: def.secondaryHex)
        let bestAge = brainSession.bestBrainAge(for: def.id)

        return Button {
            ArcadeFeedback.shared.playButtonTap()
            appState.launchSoloBrainGame(def.id)
        } label: {
            ZStack {
                NotebookCardBackground()

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        Image(systemName: def.systemImage)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                        Spacer(minLength: 4)

                        if let age = bestAge {
                            // Miniature authentic red circular hanko stamp
                            VStack(spacing: -2) {
                                Text("AGE")
                                    .font(.system(size: 6, weight: .black, design: .rounded))
                                Text("\(age)")
                                    .font(.system(size: 12, weight: .black, design: .rounded))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(ArcadeTheme.stampRed)
                            .frame(width: 32, height: 32)
                            .overlay(Circle().stroke(ArcadeTheme.stampRed, lineWidth: 1.8))
                            .rotationEffect(.degrees(-8))
                        } else {
                            rulePill(for: def.id, isPaper: true)
                        }
                    }

                    Spacer(minLength: 8)

                    Text(displayTitle(for: def))
                        .font(.system(size: 16, weight: .bold, design: .serif))
                        .foregroundStyle(ArcadeTheme.paperInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)

                    Text(conciseSubtitle(for: def.id))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(ArcadeTheme.paperMuted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(.top, 2)

                    Spacer(minLength: 8)

                    HStack(spacing: 4) {
                        Text(skillLabel(for: def.id))
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(secondary)

                        Spacer()

                        Image(systemName: "play.fill")
                            .font(.system(size: 9, weight: .black))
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
            .frame(height: 148)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(ArcadeTheme.paperShadow)
                    .offset(y: 3)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.10), lineWidth: 1)
            )
            .padding(.bottom, 3)
        }
        .buttonStyle(CartridgePressStyle(depth: 3))
        .accessibilityLabel("Play \(displayTitle(for: def)), \(def.id.usesLives ? "3 lives, no timer" : "timed")")
        .accessibilityIdentifier("home.\(def.id.rawValue)SoloButton")
    }

    @ViewBuilder
    private func rulePill(for id: MinigameID, isPaper: Bool) -> some View {
        if id.usesLives {
            HStack(spacing: 2.5) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 8.5, weight: .bold))
                Text("\(id.defaultLivesCount)")
                    .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(isPaper ? ArcadeTheme.stampRed : Color(hex: 0xFF8FA3))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                (isPaper ? ArcadeTheme.stampRed.opacity(0.11) : Color(hex: 0xFF4D6D, alpha: 0.18)),
                in: Capsule()
            )
        } else {
            Text("60s")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isPaper ? ArcadeTheme.paperMuted : ArcadeTheme.textSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    (isPaper ? Color.black.opacity(0.06) : Color.white.opacity(0.08)),
                    in: Capsule()
                )
        }
    }

    // MARK: - Quiet Colophon

    private var colophonFooter: some View {
        Text("15 games for solo and local Wi-Fi play")
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(ArcadeTheme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 12)
    }

    // MARK: - Display Copy Helpers (Clean Sentence / Title Case)

    private func displayTitle(for def: MinigameDefinition) -> String {
        switch def.id {
        case .speedMatch: return "Speed Match"
        case .memoryMatrix: return "Memory Matrix"
        case .lostInMigration: return "Lost in Migration"
        case .colorMatch: return "Color Match"
        case .chalkboardChallenge: return "Chalkboard"
        case .ebbAndFlow: return "Ebb & Flow"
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

// MARK: - Bespoke Vector Cartridge Artwork

/// Warm spotlight sunburst cover art for the Wanted! cartridge.
private struct WantedCartridgeArt: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0xFFCC42), Color(hex: 0xE87A18)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Canvas { context, size in
                let center = CGPoint(x: size.width * 0.5, y: size.height * 0.66)
                let radius = max(size.width, size.height) * 0.95
                let rays = 14
                for i in 0..<rays {
                    let a0 = (Double(i) / Double(rays)) * .pi * 2.0
                    let a1 = a0 + (.pi / Double(rays)) * 0.65
                    var wedge = Path()
                    wedge.move(to: center)
                    wedge.addLine(to: CGPoint(x: center.x + CGFloat(cos(a0)) * radius, y: center.y + CGFloat(sin(a0)) * radius))
                    wedge.addLine(to: CGPoint(x: center.x + CGFloat(cos(a1)) * radius, y: center.y + CGFloat(sin(a1)) * radius))
                    wedge.closeSubpath()
                    context.fill(wedge, with: .color(Color.white.opacity(0.11)))
                }

                // Subtle spotlight ring framing the center wanted face
                let glowR: CGFloat = 52
                let glowRect = CGRect(x: center.x - glowR, y: center.y - glowR, width: glowR * 2, height: glowR * 2)
                context.stroke(
                    Path(ellipseIn: glowRect),
                    with: .color(Color(hex: 0x3D1C04, alpha: 0.14)),
                    style: StrokeStyle(lineWidth: 2, dash: [6, 5])
                )
            }
        }
    }
}

/// Layered pine hills, segmented wood trunk, branches, and wood-chips for Timber!
private struct TimberCartridgeArt: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x1A6B4A), Color(hex: 0x0B2E21)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Canvas { context, size in
                // Distant forest ridge
                var hill = Path()
                hill.move(to: CGPoint(x: 0, y: size.height))
                hill.addLine(to: CGPoint(x: 0, y: size.height * 0.68))
                hill.addQuadCurve(
                    to: CGPoint(x: size.width * 0.55, y: size.height * 0.62),
                    control: CGPoint(x: size.width * 0.25, y: size.height * 0.42)
                )
                hill.addQuadCurve(
                    to: CGPoint(x: size.width, y: size.height * 0.54),
                    control: CGPoint(x: size.width * 0.80, y: size.height * 0.38)
                )
                hill.addLine(to: CGPoint(x: size.width, y: size.height))
                hill.closeSubpath()
                context.fill(hill, with: .color(Color(hex: 0x082218, alpha: 0.48)))

                // Background pine silhouettes
                let trees: [(x: CGFloat, h: CGFloat, alpha: Double)] = [
                    (0.52, 54, 0.28),
                    (0.62, 68, 0.34),
                    (0.91, 58, 0.28)
                ]
                for t in trees {
                    let tx = size.width * t.x
                    var pine = Path()
                    pine.move(to: CGPoint(x: tx, y: size.height - t.h))
                    pine.addLine(to: CGPoint(x: tx - t.h * 0.34, y: size.height))
                    pine.addLine(to: CGPoint(x: tx + t.h * 0.34, y: size.height))
                    pine.closeSubpath()
                    context.fill(pine, with: .color(Color(hex: 0x061A12, alpha: t.alpha)))
                }

                // Bold stylized cedar trunk on the right
                let trunkW: CGFloat = 34
                let trunkX = size.width * 0.77 - trunkW * 0.5
                let trunkRect = CGRect(x: trunkX, y: -4, width: trunkW, height: size.height + 8)
                context.fill(Path(trunkRect), with: .color(Color(hex: 0x7A4726)))
                context.fill(
                    Path(CGRect(x: trunkX + trunkW * 0.60, y: -4, width: trunkW * 0.40, height: size.height + 8)),
                    with: .color(Color(hex: 0x5A3219))
                )

                // Alternating leafy branches
                let leftBranch = CGRect(x: trunkX - 42, y: size.height * 0.24, width: 44, height: 11)
                context.fill(Path(roundedRect: leftBranch, cornerRadius: 5), with: .color(Color(hex: 0x6E3E20)))
                context.fill(
                    Path(ellipseIn: CGRect(x: trunkX - 58, y: size.height * 0.13, width: 42, height: 22)),
                    with: .color(Color(hex: 0x2FD17C))
                )

                let rightBranch = CGRect(x: trunkX + trunkW - 2, y: size.height * 0.60, width: 40, height: 11)
                context.fill(Path(roundedRect: rightBranch, cornerRadius: 5), with: .color(Color(hex: 0x5A3219)))
                context.fill(
                    Path(ellipseIn: CGRect(x: trunkX + trunkW + 14, y: size.height * 0.49, width: 40, height: 21)),
                    with: .color(Color(hex: 0x26B56A))
                )

                // Crisp wood-chip shards flying left from a fresh chop
                let chips: [(x: CGFloat, y: CGFloat, s: CGFloat)] = [
                    (trunkX - 18, size.height * 0.72, 9),
                    (trunkX - 36, size.height * 0.64, 7),
                    (trunkX - 28, size.height * 0.84, 6)
                ]
                for c in chips {
                    var tri = Path()
                    tri.move(to: CGPoint(x: c.x, y: c.y))
                    tri.addLine(to: CGPoint(x: c.x - c.s, y: c.y + c.s * 0.4))
                    tri.addLine(to: CGPoint(x: c.x - c.s * 0.2, y: c.y + c.s))
                    tri.closeSubpath()
                    context.fill(tri, with: .color(Color(hex: 0xF5C97B, alpha: 0.85)))
                }
            }
        }
    }
}

/// Sleek race track stripes and tilted equation tiles for Mathletics.
private struct MathleticsCartridgeArt: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x1D7BE0), Color(hex: 0x0B387A)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Canvas { context, size in
                // Diagonal racing track lanes
                for i in 0..<4 {
                    let y = size.height * CGFloat(0.20 + Double(i) * 0.22)
                    var lane = Path()
                    lane.move(to: CGPoint(x: 0, y: y + 12))
                    lane.addLine(to: CGPoint(x: size.width, y: y - 16))
                    context.stroke(
                        lane,
                        with: .color(Color.white.opacity(i % 2 == 0 ? 0.14 : 0.08)),
                        style: StrokeStyle(lineWidth: 2, dash: i % 2 == 0 ? [] : [8, 8])
                    )
                }

                // Soft right-side highlight glow
                let cx = size.width * 0.78
                let cy = size.height * 0.50
                let glow = GraphicsContext.Shading.radialGradient(
                    Gradient(colors: [Color(hex: 0x7FD4FF, alpha: 0.26), Color.clear]),
                    center: CGPoint(x: cx, y: cy),
                    startRadius: 6,
                    endRadius: 96
                )
                context.fill(Path(CGRect(origin: .zero, size: size)), with: glow)
            }

            HStack {
                Spacer()
                ZStack {
                    equationCard("2 + 23", angle: -8, offsetX: -38, offsetY: -18, opacity: 0.72)
                    equationCard("4 × 10", angle: 5, offsetX: -6, offsetY: 16, opacity: 0.92)
                    equationCard("= 40", angle: -3, offsetX: 30, offsetY: -10, opacity: 0.62)
                }
                .padding(.trailing, 24)
            }
            .allowsHitTesting(false)
        }
    }

    private func equationCard(_ text: String, angle: Double, offsetX: CGFloat, offsetY: CGFloat, opacity: Double) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .black, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(opacity))
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
            )
            .rotationEffect(.degrees(angle))
            .offset(x: offsetX, y: offsetY)
    }
}

/// Subtle mechanic-inspired geometric vector watermark inside each Brain Gym tile.
private struct BrainGymWatermark: View {
    let gameId: MinigameID
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let stroke = GraphicsContext.Shading.color(tint.opacity(0.24))
            let fill = GraphicsContext.Shading.color(tint.opacity(0.16))

            switch gameId {
            case .speedMatch:
                let back = CGRect(x: w * 0.16, y: h * 0.18, width: w * 0.44, height: h * 0.56)
                let front = CGRect(x: w * 0.36, y: h * 0.28, width: w * 0.44, height: h * 0.56)
                context.stroke(Path(roundedRect: back, cornerRadius: 7), with: stroke, lineWidth: 2)
                context.fill(Path(roundedRect: front, cornerRadius: 7), with: fill)
                context.stroke(Path(roundedRect: front, cornerRadius: 7), with: stroke, lineWidth: 2)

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
                            context.stroke(path, with: fill, lineWidth: 1.4)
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
                        with: flip ? GraphicsContext.Shading.color(tint.opacity(0.36)) : stroke,
                        style: StrokeStyle(lineWidth: flip ? 2.6 : 1.8, lineCap: .round, lineJoin: .round)
                    )
                }

            case .colorMatch:
                let top = CGRect(x: w * 0.18, y: h * 0.22, width: w * 0.64, height: h * 0.22)
                let bot = CGRect(x: w * 0.18, y: h * 0.56, width: w * 0.64, height: h * 0.22)
                context.stroke(Path(roundedRect: top, cornerRadius: 6), with: stroke, lineWidth: 2)
                context.fill(Path(roundedRect: bot, cornerRadius: 6), with: fill)
                context.stroke(Path(roundedRect: bot, cornerRadius: 6), with: stroke, lineWidth: 2)

            case .chalkboardChallenge:
                let left = CGRect(x: w * 0.14, y: h * 0.28, width: w * 0.28, height: h * 0.44)
                let right = CGRect(x: w * 0.58, y: h * 0.22, width: w * 0.28, height: h * 0.50)
                context.fill(Path(roundedRect: left, cornerRadius: 5), with: fill)
                context.stroke(Path(roundedRect: right, cornerRadius: 5), with: stroke, lineWidth: 2)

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

            default:
                break
            }
        }
    }
}

/// Authentic warm ruled stationery backdrop for DS Brain Age workbook cards.
private struct NotebookCardBackground: View {
    var body: some View {
        ZStack {
            ArcadeTheme.paper
            Canvas { context, size in
                let step: CGFloat = 19
                var y: CGFloat = 22
                while y < size.height {
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: y))
                    line.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(line, with: .color(ArcadeTheme.paperRule), lineWidth: 0.9)
                    y += step
                }
                var margin = Path()
                margin.move(to: CGPoint(x: 11, y: 0))
                margin.addLine(to: CGPoint(x: 11, y: size.height))
                context.stroke(margin, with: .color(ArcadeTheme.paperMargin), lineWidth: 1.1)
            }
        }
    }
}

import SwiftUI

/// Main Minigames Hub screen with Playable Character Selector (Mario, Luigi, Peach, Yoshi),
/// GitHub auto-update indicator, Custom Face Studio access, and Solo / P2P Multiplayer launching
/// for all 5 minigames: Wanted!, Timber!, Hot Rope Jump, Snowball Summit, and Booksquirm.
public struct HomeView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var faceStore: FaceStore
    @ObservedObject var updater: GitHubUpdater
    @ObservedObject var p2p: P2PMultiplayerSession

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

                        CharacterPickerStrip(selected: $p2p.localCharacter)

                        featuredWantedCard

                        customFacesQuickCard

                        featuredTimberCard

                        featuredHotRopeJumpCard

                        featuredSnowballSummitCard

                        featuredBooksquirmCard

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
                case .hotRopeJump:
                    HotRopeJumpView(viewModel: appState.hotRopeJumpViewModel) {
                        appState.dismissGame()
                    }
                case .snowballSummit:
                    SnowballSummitView(viewModel: appState.snowballSummitViewModel) {
                        appState.dismissGame()
                    }
                case .booksquirm:
                    BooksquirmView(viewModel: appState.booksquirmViewModel) {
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
            updater.performOneTapUpdate()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 22, weight: .black))
                    .foregroundStyle(.black)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Update v\(version) Ready")
                        .font(.system(size: 15, weight: .black, design: .rounded))
                        .foregroundStyle(.black)
                    Text("Tap to update now")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.black.opacity(0.75))
                }
                Spacer()
                Text("UPDATE")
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

    // MARK: - Featured WANTED! Minigame Card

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
                        Label("1–8 Players", systemImage: "person.2.fill")
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.35), in: Capsule())
                    }

                    Text("WANTED!")
                        .font(.system(size: 36, weight: .black, design: .rounded))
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

            VStack(spacing: 10) {
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    appState.launchSoloWanted()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "play.fill")
                        Text("Play Solo Arcade")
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

                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    appState.openLobby(for: .wanted)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "wifi")
                        Text("Multiplayer Race (Host / Join)")
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        Spacer()
                        Text("P2P")
                            .font(.system(size: 11, weight: .black, design: .monospaced))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(ArcadeTheme.mint, in: Capsule())
                    }
                    .font(.system(size: 15, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .background(Color.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(ArcadeTheme.mint.opacity(0.45), lineWidth: 1.5))
                }
                .accessibilityIdentifier("home.multiplayerButton")
            }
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

    // MARK: - Featured TIMBER! Minigame Card

    private var featuredTimberCard: some View {
        partyGameCard(
            badge: "★ MINIGAME #2 ★",
            title: "TIMBER!",
            emojiLead: "🪓",
            emojiTrail: "🌲",
            summary: "Chop an endless tree with a branch at every chop! Tap the safe side opposite each branch or take a 0.5s bonk penalty!",
            gradient: [Color(red: 0.16, green: 0.72, blue: 0.44), Color(red: 0.08, green: 0.36, blue: 0.24)],
            accentColor: ArcadeTheme.mint,
            soloTitle: "Play Solo Chop Blitz",
            soloBadge: appState.timberViewModel.soloBestChops > 0 ? "BEST \(appState.timberViewModel.soloBestChops)" : nil,
            soloId: "home.timberSoloButton",
            multiTitle: "Timber Race (Host / Join)",
            multiId: "home.timberMultiplayerButton",
            onSolo: { appState.launchSoloTimber() },
            onMulti: { appState.openLobby(for: .timber) }
        )
    }

    // MARK: - Featured HOT ROPE JUMP Card (Mario Party)

    private var featuredHotRopeJumpCard: some View {
        partyGameCard(
            badge: "★ MARIO PARTY #3 ★",
            title: "HOT ROPE JUMP",
            emojiLead: "🔥",
            emojiTrail: "🦘",
            summary: "Leap over the blazing fireball jump rope as the rhythm speeds up and throws tricky fake-outs!",
            gradient: [Color(red: 0.96, green: 0.36, blue: 0.14), Color(red: 0.58, green: 0.09, blue: 0.10)],
            accentColor: Color(red: 1.0, green: 0.56, blue: 0.20),
            soloTitle: "Jump vs CPU (\(p2p.localCharacter.displayName))",
            soloBadge: appState.hotRopeJumpViewModel.soloBestJumps > 0 ? "BEST \(appState.hotRopeJumpViewModel.soloBestJumps)" : nil,
            soloId: "home.hotRopeSoloButton",
            multiTitle: "Hot Rope Party (Host / Join)",
            multiId: "home.hotRopeMultiplayerButton",
            onSolo: { appState.launchSoloHotRopeJump() },
            onMulti: { appState.openLobby(for: .hotRopeJump) }
        )
    }

    // MARK: - Featured SNOWBALL SUMMIT Card (Mario Party)

    private var featuredSnowballSummitCard: some View {
        partyGameCard(
            badge: "★ MARIO PARTY #4 ★",
            title: "SNOWBALL SUMMIT",
            emojiLead: "❄️",
            emojiTrail: "🏔️",
            summary: "Roll & pack a giant snowball, aim, and blast Mario, Luigi, Peach & Yoshi off the shrinking icy peak!",
            gradient: [Color(red: 0.22, green: 0.64, blue: 0.96), Color(red: 0.10, green: 0.26, blue: 0.56)],
            accentColor: ArcadeTheme.sky,
            soloTitle: "Brawl vs CPU (\(p2p.localCharacter.displayName))",
            soloBadge: appState.snowballSummitViewModel.soloWins > 0 ? "WINS \(appState.snowballSummitViewModel.soloWins)" : nil,
            soloId: "home.snowballSoloButton",
            multiTitle: "Summit Brawl (Host / Join)",
            multiId: "home.snowballMultiplayerButton",
            onSolo: { appState.launchSoloSnowballSummit() },
            onMulti: { appState.openLobby(for: .snowballSummit) }
        )
    }

    // MARK: - Featured BOOKSQUIRM Card (Mario Party)

    private var featuredBooksquirmCard: some View {
        partyGameCard(
            badge: "★ MARIO PARTY #5 ★",
            title: "BOOKSQUIRM",
            emojiLead: "📖",
            emojiTrail: "⭐️",
            summary: "Sprint into the shaped cut-out holes before the giant picture-book page slams flat and squishes you!",
            gradient: [Color(red: 0.62, green: 0.34, blue: 0.92), Color(red: 0.28, green: 0.14, blue: 0.52)],
            accentColor: Color(red: 0.80, green: 0.56, blue: 1.0),
            soloTitle: "Survive vs CPU (\(p2p.localCharacter.displayName))",
            soloBadge: appState.booksquirmViewModel.soloBestPages > 0 ? "BEST \(appState.booksquirmViewModel.soloBestPages)" : nil,
            soloId: "home.booksquirmSoloButton",
            multiTitle: "Booksquirm Party (Host / Join)",
            multiId: "home.booksquirmMultiplayerButton",
            onSolo: { appState.launchSoloBooksquirm() },
            onMulti: { appState.openLobby(for: .booksquirm) }
        )
    }

    // MARK: - Shared Party Game Card Template

    private func partyGameCard(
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
        multiTitle: String,
        multiId: String,
        onSolo: @escaping () -> Void,
        onMulti: @escaping () -> Void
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
                        Label("1–8 Players", systemImage: "person.2.fill")
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.32), in: Capsule())
                    }

                    HStack(spacing: 8) {
                        Text(emojiLead)
                            .font(.system(size: 28))
                        Text(title)
                            .font(.system(size: 28, weight: .black, design: .rounded))
                            .tracking(1.2)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(emojiTrail)
                            .font(.system(size: 28))
                    }

                    Text(summary)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                        .multilineTextAlignment(.center)
                }
                .padding(16)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            VStack(spacing: 10) {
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

                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    onMulti()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "wifi")
                        Text(multiTitle)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        Spacer()
                        Text("P2P")
                            .font(.system(size: 11, weight: .black, design: .monospaced))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(accentColor, in: Capsule())
                    }
                    .font(.system(size: 15, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .background(Color.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(accentColor.opacity(0.45), lineWidth: 1.5))
                }
                .accessibilityIdentifier(multiId)
            }
        }
        .padding(16)
        .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(accentColor.opacity(0.28), lineWidth: 1))
    }

    // MARK: - Future Minigames Platform Card

    private var architectureReadyCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.grid.2x2.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(ArcadeTheme.sky)
                .frame(width: 42, height: 42)
                .background(ArcadeTheme.sky.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text("5 Party Minigames & 4 Characters")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("Push new games to GitHub and update straight from inside the app.")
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

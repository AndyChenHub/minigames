import SwiftUI

/// Unified full-screen host for all Brain Training minigames.
/// Provides signature themed backdrops, non-overlapping top HUD, live joined-players-only P2P strip,
/// synchronized 3-2-1-GO countdown overlay, exit confirmation dialog, disconnect banner, and results podium.
public struct BrainGameHostView: View {
    @ObservedObject var session: BrainSessionViewModel
    let onExit: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var showExitConfirm = false
    @State private var isRestarting = false

    public init(session: BrainSessionViewModel, onExit: @escaping () -> Void) {
        self.session = session
        self.onExit = onExit
    }

    private var def: MinigameDefinition { session.definition }
    private var isLightTheme: Bool { def.category == .brainAge }
    private var accentColor: Color { Color(hex: def.primaryHex) }

    public var body: some View {
        ZStack {
            backdropView

            if case .finished = session.phase {
                BrainResultsView(
                    session: session,
                    isLightTheme: isLightTheme,
                    accentColor: accentColor,
                    onPlayAgain: { difficulty in
                        guard !isRestarting, session.phase == .finished else { return }
                        isRestarting = true
                        if session.mode == .solo {
                            session.startSolo(
                                gameId: session.gameId,
                                config: BrainMatchConfig(
                                    difficulty: difficulty,
                                    durationSeconds: session.config.durationSeconds,
                                    useLivesMode: session.config.useLivesMode,
                                    livesCount: session.config.livesCount
                                )
                            )
                        } else if session.isHost {
                            session.startMultiplayerAsHost(gameId: session.gameId)
                        }
                    },
                    onPlayAgainWithConfig: { nextConfig in
                        guard !isRestarting, session.phase == .finished else { return }
                        isRestarting = true
                        if session.mode == .solo {
                            session.saveSoloModePreference(
                                useLives: nextConfig.resolvedUsesLives(for: session.gameId),
                                for: session.gameId
                            )
                            session.startSolo(gameId: session.gameId, config: nextConfig)
                        } else if session.isHost {
                            session.p2pSession.brainConfig = nextConfig
                            session.startMultiplayerAsHost(gameId: session.gameId)
                        }
                    },
                    onExit: {
                        session.leaveMatch()
                        onExit()
                    }
                )
                .id(session.matchInstanceId)
            } else {
                VStack(spacing: 6) {
                    BrainTopHUD(
                        session: session,
                        isLightTheme: isLightTheme,
                        accentColor: accentColor,
                        onRequestExit: { showExitConfirm = true }
                    )

                    if session.standings.count > 1 {
                        BrainMultiplayerStrip(
                            session: session,
                            isLightTheme: isLightTheme,
                            accentColor: accentColor
                        )
                    }

                    BrainFeedbackStrip(feedback: session.feedback, isLightTheme: isLightTheme)

                    ZStack {
                        activeGameBody
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .allowsHitTesting(session.phase == .playing && !session.isLocalEliminated)

                        if session.mode != .solo,
                           session.usesLives,
                           session.isLocalEliminated,
                           session.phase == .playing,
                           session.standings.contains(where: { $0.wrongCount < session.maxLives }) {
                            VStack(spacing: 10) {
                                Image(systemName: "heart.slash.fill")
                                    .font(.system(size: 30, weight: .bold))
                                    .foregroundStyle(ArcadeTheme.stampRed)
                                Text("Out of lives")
                                    .font(.system(size: 20, weight: isLightTheme ? .bold : .black, design: isLightTheme ? .serif : .rounded))
                                    .foregroundStyle(isLightTheme ? ArcadeTheme.paperInk : ArcadeTheme.textPrimary)
                                Text("Score \(session.localScore) — watching remaining players…")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(isLightTheme ? ArcadeTheme.paperMuted : ArcadeTheme.textSecondary)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(.horizontal, 24)
                            .padding(.vertical, 20)
                            .background(
                                (isLightTheme ? Color(hex: 0xFAF6EC).opacity(0.97) : ArcadeTheme.surfaceRaised.opacity(0.95)),
                                in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .strokeBorder(ArcadeTheme.stampRed.opacity(0.45), lineWidth: 1.4)
                            )
                            .shadow(color: Color.black.opacity(isLightTheme ? 0.16 : 0.42), radius: 16, y: 6)
                            .padding(24)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 14)
                .padding(.top, 2)
                .padding(.bottom, 12)
            }

            if case .readyLeadIn = session.phase {
                GameCountdownOverlay(
                    title: def.shortTitle,
                    subtitle: countdownSubtitle(for: session.gameId),
                    accentColor: accentColor,
                    countdownNumber: session.countdownNumber,
                    isLightBackdrop: isLightTheme
                )
            } else if session.showGoFlash {
                GameCountdownOverlay(
                    title: def.shortTitle,
                    subtitle: "Go!",
                    accentColor: accentColor,
                    countdownNumber: 0,
                    isLightBackdrop: isLightTheme
                )
            }

            if let msg = session.disconnectBanner {
                disconnectOverlay(message: msg)
            }
        }
        .environment(\.colorScheme, isLightTheme ? .light : .dark)
        .statusBarHidden(true)
        .onChange(of: session.matchInstanceId) { _, _ in
            isRestarting = false
        }
        .onChange(of: session.phase) { _, newPhase in
            if newPhase != .finished {
                isRestarting = false
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if showExitConfirm {
                session.pauseSolo()
            } else {
                session.handleScenePhase(newPhase)
            }
        }
        .onChange(of: showExitConfirm) { _, isShowing in
            if isShowing {
                session.pauseSolo()
            } else if scenePhase == .active {
                session.resumeSolo()
            }
        }
        .confirmationDialog("Leave \(def.shortTitle)?", isPresented: $showExitConfirm, titleVisibility: .visible) {
            Button("Leave Game", role: .destructive) {
                session.leaveMatch()
                onExit()
            }
            Button("Keep Playing", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var backdropView: some View {
        if isLightTheme {
            DSNotebookBackdrop()
        } else {
            let palette = brainGymBackdropPalette(for: session.gameId)
            ZStack {
                LinearGradient(
                    colors: [palette.top, palette.bottom],
                    startPoint: .top,
                    endPoint: .bottom
                )

                RadialGradient(
                    colors: [
                        palette.primaryGlow.opacity(0.34),
                        palette.primaryGlow.opacity(0.10),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.78, y: 0.14),
                    startRadius: 12,
                    endRadius: 340
                )

                RadialGradient(
                    colors: [
                        palette.secondaryGlow.opacity(0.22),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.18, y: 0.84),
                    startRadius: 16,
                    endRadius: 300
                )

                StageFilmGrainOverlay(opacity: 0.034)
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
        }
    }

    private func brainGymBackdropPalette(
        for id: MinigameID
    ) -> (top: Color, bottom: Color, primaryGlow: Color, secondaryGlow: Color) {
        switch id {
        case .speedMatch:
            return (Color(hex: 0x1D0E0D), Color(hex: 0x0A080B), Color(hex: 0xE05A2B), Color(hex: 0x8F2418))
        case .memoryMatrix:
            return (Color(hex: 0x0A1B20), Color(hex: 0x080A0F), Color(hex: 0x14B8A6), Color(hex: 0x0F5C6E))
        case .lostInMigration:
            return (Color(hex: 0x1F101B), Color(hex: 0x0B0812), Color(hex: 0xE1486C), Color(hex: 0x6D2856))
        case .colorMatch:
            return (Color(hex: 0x170E26), Color(hex: 0x090810), Color(hex: 0x7C3AED), Color(hex: 0x4C1D95))
        case .chalkboardChallenge:
            return (Color(hex: 0x0B1A12), Color(hex: 0x080B09), Color(hex: 0x229954), Color(hex: 0x14532D))
        case .echoPulse:
            return (Color(hex: 0x1F190A), Color(hex: 0x0A0B12), Color(hex: 0xF59E0B), Color(hex: 0x0E7490))
        default:
            return (Color(hex: 0x081B22), Color(hex: 0x070A10), Color(hex: 0x10B981), Color(hex: 0x0E7490))
        }
    }

    @ViewBuilder
    private var activeGameBody: some View {
        switch session.gameId {
        case .speedMatch:
            SpeedMatchGameView(session: session)
        case .memoryMatrix:
            MemoryMatrixGameView(session: session)
        case .lostInMigration:
            LostInMigrationGameView(session: session)
        case .colorMatch:
            ColorMatchGameView(session: session)
        case .chalkboardChallenge:
            ChalkboardChallengeGameView(session: session)
        case .ebbAndFlow:
            EbbAndFlowGameView(session: session)
        case .echoPulse:
            EchoPulseGameView(session: session)
        case .lowToHigh:
            LowToHighGameView(session: session)
        case .headCount:
            HeadCountGameView(session: session)
        case .triangleMath:
            TriangleMathGameView(session: session)
        case .connectMaze:
            ConnectMazeGameView(session: session)
        case .numberCruncher:
            NumberCruncherGameView(session: session)
        case .timeLapse:
            TimeLapseGameView(session: session)
        case .wanted, .timber, .colorDrop, .mathletics, .overload, .starSnatch:
            EmptyView()
        }
    }

    private func countdownSubtitle(for id: MinigameID) -> String {
        let base: String
        switch id {
        case .speedMatch: base = "Match each card N cards back as levels rise"
        case .memoryMatrix: base = "Remember the glowing tiles"
        case .lostInMigration: base = "Swipe the way the center bird faces"
        case .colorMatch: base = "Compare top word meaning to bottom ink"
        case .chalkboardChallenge: base = "Pick the greater expression"
        case .ebbAndFlow: base = "Green means pointing, orange means moving"
        case .echoPulse: base = "Watch the ring glow, then echo the notes"
        case .lowToHigh: base = "Tap 1 to hide, then recall in order"
        case .headCount: base = "Count who stays inside"
        case .triangleMath: base = "Solve down to the bottom tip"
        case .connectMaze: base = "Link A, 1, B, 2, C, 3 in order"
        case .numberCruncher: base = "Read the prompt and count fast"
        case .timeLapse: base = "Find the elapsed time between clocks"
        case .wanted, .timber, .colorDrop, .mathletics, .overload, .starSnatch:
            return "Get ready"
        }
        let rule = session.usesLives
            ? "\(session.maxLives) lives"
            : "\(Int(session.config.durationSeconds.rounded()))s"
        return "\(base) · \(rule)"
    }

    private func disconnectOverlay(message: String) -> some View {
        ZStack {
            Color.black.opacity(0.68).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(ArcadeTheme.gold)
                Text(message)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                    .multilineTextAlignment(.center)
                Button {
                    session.leaveMatch()
                    onExit()
                } label: {
                    Text("Back to home")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(ArcadeTheme.stageInk)
                        .padding(.horizontal, 26)
                        .frame(minHeight: 48)
                }
                .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 13))
            }
            .padding(26)
            .background(ArcadeTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.45), radius: 20, y: 8)
            .padding(24)
        }
    }
}

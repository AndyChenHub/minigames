import SwiftUI

/// Unified full-screen host for all 12 Lumosity-style & DS Brain Age minigames.
/// Provides signature themed backdrops, non-overlapping top HUD, live joined-players-only P2P strip,
/// synchronized 3-2-1-GO countdown overlay, exit confirmation dialog, disconnect banner, and results podium.
public struct BrainGameHostView: View {
    @ObservedObject var session: BrainSessionViewModel
    let onExit: () -> Void

    @State private var showExitConfirm = false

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
                        if session.mode == .solo {
                            session.startSolo(
                                gameId: session.gameId,
                                config: BrainMatchConfig(
                                    difficulty: difficulty,
                                    durationSeconds: session.config.durationSeconds,
                                    useLivesMode: session.config.useLivesMode
                                )
                            )
                        } else if session.isHost {
                            session.startMultiplayerAsHost(gameId: session.gameId)
                        }
                    },
                    onPlayAgainWithConfig: { nextConfig in
                        if session.mode == .solo {
                            session.saveSoloModePreference(
                                useLives: nextConfig.resolvedUsesLives(for: session.gameId),
                                for: session.gameId
                            )
                            session.startSolo(gameId: session.gameId, config: nextConfig)
                        } else if session.isHost {
                            session.startMultiplayerAsHost(gameId: session.gameId)
                        }
                    },
                    onExit: {
                        session.leaveMatch()
                        onExit()
                    }
                )
            } else {
                VStack(spacing: 8) {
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
                                    .font(.system(size: 20, weight: .black, design: isLightTheme ? .serif : .rounded))
                                    .foregroundStyle(ArcadeTheme.textPrimary)
                                Text("Score \(session.localScore) — watching remaining players…")
                                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(ArcadeTheme.textSecondary)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(.horizontal, 24)
                            .padding(.vertical, 20)
                            .consolePanel(cornerRadius: 22, fill: ArcadeTheme.surfaceRaised.opacity(0.95), borderColor: ArcadeTheme.stampRed.opacity(0.45))
                            .padding(24)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 14)
                .padding(.top, 6)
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
        .statusBarHidden(true)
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
            switch session.gameId {
            case .speedMatch:
                LinearGradient(
                    colors: [Color(red: 0.28, green: 0.12, blue: 0.10), Color(red: 0.12, green: 0.06, blue: 0.10)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ).ignoresSafeArea()
            case .memoryMatrix:
                LinearGradient(
                    colors: [Color(red: 0.06, green: 0.17, blue: 0.21), Color(red: 0.04, green: 0.08, blue: 0.13)],
                    startPoint: .top,
                    endPoint: .bottom
                ).ignoresSafeArea()
            case .lostInMigration:
                LinearGradient(
                    colors: [Color(red: 0.30, green: 0.14, blue: 0.24), Color(red: 0.12, green: 0.08, blue: 0.18)],
                    startPoint: .top,
                    endPoint: .bottom
                ).ignoresSafeArea()
            case .colorMatch:
                LinearGradient(
                    colors: [Color(red: 0.20, green: 0.10, blue: 0.34), Color(red: 0.08, green: 0.06, blue: 0.16)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ).ignoresSafeArea()
            case .chalkboardChallenge:
                LinearGradient(
                    colors: [Color(red: 0.07, green: 0.15, blue: 0.11), Color(red: 0.04, green: 0.08, blue: 0.06)],
                    startPoint: .top,
                    endPoint: .bottom
                ).ignoresSafeArea()
            default:
                LinearGradient(
                    colors: [Color(red: 0.04, green: 0.18, blue: 0.24), Color(red: 0.03, green: 0.09, blue: 0.14)],
                    startPoint: .top,
                    endPoint: .bottom
                ).ignoresSafeArea()
            }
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
        case .wanted, .timber, .mathletics:
            EmptyView()
        }
    }

    private func countdownSubtitle(for id: MinigameID) -> String {
        switch id {
        case .speedMatch: return "Match each card to the one before it"
        case .memoryMatrix: return "Remember the glowing tiles (3 lives)"
        case .lostInMigration: return "Swipe the way the center bird faces"
        case .colorMatch: return "Compare top word meaning to bottom ink"
        case .chalkboardChallenge: return "Pick the greater expression"
        case .ebbAndFlow: return "Green means pointing, orange means moving"
        case .lowToHigh: return "Tap 1 to hide, then recall in order (3 lives)"
        case .headCount: return "Count who stays inside (3 lives)"
        case .triangleMath: return "Solve down to the bottom tip"
        case .connectMaze: return "Link A, 1, B, 2, C, 3 in order"
        case .numberCruncher: return "Read the prompt and count fast"
        case .timeLapse: return "Find the elapsed time between clocks"
        case .wanted, .timber, .mathletics: return "Get ready"
        }
    }

    private func disconnectOverlay(message: String) -> some View {
        ZStack {
            Color.black.opacity(0.68).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(ArcadeTheme.gold)
                Text(message)
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                    .multilineTextAlignment(.center)
                Button {
                    session.leaveMatch()
                    onExit()
                } label: {
                    Text("Back to home")
                        .font(.system(size: 15, weight: .black, design: .rounded))
                        .foregroundStyle(ArcadeTheme.inkOnGold)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 12)
                }
                .buttonStyle(
                    TactileKeycapStyle(
                        fill: ArcadeTheme.goldButtonGradient,
                        lipColor: ArcadeTheme.goldLip,
                        cornerRadius: 15,
                        lipHeight: 3.5
                    )
                )
            }
            .padding(26)
            .consolePanel(cornerRadius: 24, fill: ArcadeTheme.surfaceRaised)
        }
    }
}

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
                                config: BrainMatchConfig(difficulty: difficulty, durationSeconds: session.config.durationSeconds)
                            )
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
                                    .font(.system(size: 34, weight: .black))
                                    .foregroundStyle(Color(red: 0.94, green: 0.28, blue: 0.34))
                                Text("OUT OF LIVES")
                                    .font(.system(size: 20, weight: .black, design: .rounded))
                                    .foregroundStyle(.white)
                                Text("Score: \(session.localScore) • Watching remaining players…")
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.84))
                                    .multilineTextAlignment(.center)
                            }
                            .padding(.horizontal, 24)
                            .padding(.vertical, 20)
                            .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .stroke(Color.white.opacity(0.24), lineWidth: 1.4)
                            )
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
                    title: def.title,
                    subtitle: countdownSubtitle(for: session.gameId),
                    accentColor: accentColor,
                    countdownNumber: session.countdownNumber,
                    isLightBackdrop: isLightTheme
                )
            } else if session.showGoFlash {
                GameCountdownOverlay(
                    title: def.title,
                    subtitle: "GO!",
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
        case .speedMatch: return "MATCH EACH CARD TO THE PREVIOUS ONE!"
        case .memoryMatrix: return "REMEMBER THE GLOWING TILES! (3 LIVES • NO TIMER)"
        case .lostInMigration: return "FOLLOW THE CENTER BIRD!"
        case .colorMatch: return "TOP MEANING = BOTTOM INK COLOR?"
        case .chalkboardChallenge: return "TAP THE GREATER EXPRESSION!"
        case .ebbAndFlow: return "GREEN = POINT • ORANGE = MOVE"
        case .lowToHigh: return "TAP 1 TO HIDE, THEN RECALL! (3 LIVES)"
        case .headCount: return "COUNT WHO STAYS INSIDE! (3 LIVES)"
        case .triangleMath: return "SOLVE DOWN TO THE BOTTOM TIP!"
        case .connectMaze: return "LINK A → 1 → B → 2 → C → 3!"
        case .numberCruncher: return "READ THE PROMPT & COUNT FAST!"
        case .timeLapse: return "FIND THE ELAPSED CLOCK TIME!"
        case .wanted, .timber, .mathletics: return "GET READY!"
        }
    }

    private func disconnectOverlay(message: String) -> some View {
        ZStack {
            Color.black.opacity(0.68).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(ArcadeTheme.gold)
                Text(message)
                    .font(.system(size: 18, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                Button("Back to Home") {
                    session.leaveMatch()
                    onExit()
                }
                .font(.system(size: 15, weight: .black, design: .rounded))
                .foregroundStyle(.black)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(ArcadeTheme.gold, in: Capsule())
            }
            .padding(28)
            .background(Color(red: 0.10, green: 0.14, blue: 0.22), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }
}

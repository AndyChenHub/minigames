import SwiftUI

/// Full-bleed twilight lantern reflex & fake-out duel arena for STAR SNATCH!
/// Uses layered radial lighting (zero Rising-Sun rays), soft ambient blurred shadows,
/// 0 ms touch-down input with `@GestureState` cancellation mirroring, and full motion gating.
public struct StarSnatchGameView: View {
    @ObservedObject public var viewModel: StarSnatchViewModel
    public let onExit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @GestureState private var isPadPressed: Bool = false
    @State private var padTouchLatched: Bool = false
    @State private var showExitConfirmation: Bool = false
    @State private var foulShakePhase: CGFloat = 0

    private let twilightAccent = Color(hex: 0xA78BFA)
    private let twilightDeep = Color(hex: 0x4C1D95)

    public init(viewModel: StarSnatchViewModel, onExit: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onExit = onExit
    }

    private var isQuiesced: Bool {
        ArcadeTheme.isUITestQuiesce
    }

    private var isMotionPaused: Bool {
        isQuiesced || reduceMotion
    }

    private var isTimelinePaused: Bool {
        if isQuiesced || viewModel.isPaused || viewModel.phase == .finished {
            return true
        }
        if viewModel.phase == .readyLeadIn {
            return true
        }
        return false
    }

    private var timelineInterval: TimeInterval {
        if isQuiesced {
            return 1.0
        }
        if reduceMotion {
            return 1.0 / 20.0
        }
        return 1.0 / 60.0
    }

    public var body: some View {
        ZStack {
            twilightBackdrop
                .ignoresSafeArea()

            if viewModel.phase == .finished {
                StarSnatchResultsView(
                    viewModel: viewModel,
                    onPlayAgain: { nextConfig in
                        viewModel.requestPlayAgain(with: nextConfig)
                    },
                    onExit: {
                        viewModel.leaveMatch()
                        onExit()
                    }
                )
            } else {
                GeometryReader { viewport in
                    let isCompact = viewport.size.height < 690
                    let showTicker = !viewModel.isSolo && viewModel.standings.count >= 2
                    let padHeight = min(300, max(188, viewport.size.height * (isCompact ? 0.335 : 0.345)))

                    VStack(spacing: isCompact ? 8 : 11) {
                        topHUD

                        if showTicker {
                            multiplayerRosterTicker
                                .frame(height: 42)
                        }

                        courtyardStage(isCompact: isCompact)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .frame(minHeight: isCompact ? 200 : 250)
                            .modifier(SnatchHorizontalShake(amount: isMotionPaused ? 0 : 7, shakes: 3, animatableData: foulShakePhase))

                        snatchTapPad(isCompact: isCompact)
                            .frame(height: padHeight)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, isCompact ? 6 : 10)
                    .padding(.bottom, isCompact ? 10 : 14)
                    .frame(maxWidth: 540)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                // Opening 3-2-1 countdown medallion or crisp brief duel title card
                if viewModel.phase == .readyLeadIn && viewModel.disconnectBanner == nil {
                    if viewModel.isInitialCountdown {
                        GameCountdownOverlay(
                            title: "STAR SNATCH!",
                            subtitle: "Wait for the gold bell. Ignore fake-outs.",
                            accentColor: twilightAccent,
                            countdownNumber: viewModel.countdownNumber,
                            isLightBackdrop: false
                        )
                    } else {
                        betweenDuelCallout
                            .allowsHitTesting(false)
                    }
                } else if viewModel.showGoFlash && viewModel.disconnectBanner == nil {
                    GameCountdownOverlay(
                        title: "STAR SNATCH!",
                        subtitle: "Hold steady…",
                        accentColor: ArcadeTheme.gold,
                        countdownNumber: 0,
                        isLightBackdrop: false
                    )
                }

                if viewModel.isSolo && viewModel.isPaused && !showExitConfirmation {
                    soloPauseOverlay
                }

                if let disconnectMessage = viewModel.disconnectBanner {
                    disconnectOverlay(message: disconnectMessage)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onDisappear {
            padTouchLatched = false
        }
        .onChange(of: scenePhase) { _, newPhase in
            viewModel.handleScenePhase(newPhase)
        }
        .onChange(of: showExitConfirmation) { _, presented in
            viewModel.setExitDialogPresented(presented)
        }
        .onChange(of: isPadPressed) { _, pressed in
            if !pressed {
                padTouchLatched = false
            }
        }
        .onChange(of: viewModel.foulFlashTrigger) { _, newValue in
            guard !isMotionPaused else { return }
            withAnimation(.easeOut(duration: 0.30)) {
                foulShakePhase = CGFloat(newValue)
            }
        }
        .confirmationDialog("Leave Star Snatch?", isPresented: $showExitConfirmation, titleVisibility: .visible) {
            Button("Leave Game", role: .destructive) {
                viewModel.leaveMatch()
                onExit()
            }
            Button("Keep Playing", role: .cancel) {}
        }
    }

    // MARK: - Edge-to-Edge Atmospheric Sky

    private var twilightBackdrop: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x221138), Color(hex: 0x150C26), Color(hex: 0x0E0B1A)],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [
                    (viewModel.phase == .cueLive ? ArcadeTheme.gold : twilightAccent)
                        .opacity(viewModel.phase == .cueLive ? 0.24 : 0.16),
                    Color.clear
                ],
                center: UnitPoint(x: 0.50, y: 0.24),
                startRadius: 20,
                endRadius: 340
            )
            .animation(isMotionPaused ? nil : .easeOut(duration: 0.14), value: viewModel.phase == .cueLive)

            StageFilmGrainOverlay(opacity: 0.036)
        }
    }

    // MARK: - Top HUD

    private var topHUD: some View {
        HStack(spacing: 8) {
            Button {
                ArcadeFeedback.shared.playButtonTap()
                showExitConfirmation = true
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .frame(width: 44, height: 44)
                    .background(Color(hex: 0x160D28, alpha: 0.86), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.32), radius: 8, y: 3)
            }
            .buttonStyle(CartridgePressStyle(depth: 1))
            .accessibilityLabel("Leave Star Snatch")
            .accessibilityIdentifier("starSnatch.exitButton")

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                Text(viewModel.isSolo
                     ? "Round \(viewModel.roundIndex + 1)"
                     : "Duel \(viewModel.roundIndex + 1)/\(viewModel.totalMultiplayerRounds)")
                    .font(.system(size: 13.5, weight: .black))
                    .fontWidth(.condensed)
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                if viewModel.currentRound?.isFinalMultiplier == true {
                    Text("1.5×")
                        .font(.system(size: 11, weight: .black))
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.inkOnGold)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(ArcadeTheme.gold, in: Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                } else if viewModel.config.difficulty >= 2 {
                    Text("Hard")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(hex: 0xDDD6FE))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(twilightDeep.opacity(0.85), in: Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.horizontal, 13)
            .frame(height: 38)
            .background(Color(hex: 0x160D28, alpha: 0.86), in: Capsule())
            .overlay(
                Capsule().strokeBorder(
                    (viewModel.currentRound?.isFinalMultiplier == true ? ArcadeTheme.gold : twilightAccent).opacity(0.38),
                    lineWidth: 1
                )
            )
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("starSnatch.roundBadge")

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                if viewModel.isSolo {
                    if let rem = viewModel.soloRemainingSeconds {
                        let secs = max(0, Int(ceil(rem)))
                        HStack(spacing: 3) {
                            Image(systemName: "timer")
                                .font(.system(size: 11.5, weight: .bold))
                            Text("\(secs)s")
                                .font(.system(size: 13, weight: .black, design: .monospaced))
                                .monospacedDigit()
                        }
                        .foregroundStyle(secs <= 10 ? ArcadeTheme.coral : ArcadeTheme.stageWhite)
                    } else {
                        HStack(spacing: 3) {
                            ForEach(0..<viewModel.soloMaxLives, id: \.self) { index in
                                let filled = index < viewModel.soloLives
                                Image(systemName: filled ? "heart.fill" : "heart")
                                    .font(.system(size: viewModel.soloMaxLives >= 5 ? 10.5 : 12, weight: .bold))
                                    .foregroundStyle(filled ? ArcadeTheme.coral : Color.white.opacity(0.28))
                            }
                        }
                        .accessibilityLabel("\(viewModel.soloLives) of \(viewModel.soloMaxLives) lives remaining")
                    }
                }

                Text("\(viewModel.localScoreValue)")
                    .font(.system(size: 14, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.gold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 38)
            .background(Color(hex: 0x160D28, alpha: 0.86), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(viewModel.isSolo
                ? "Score \(viewModel.localScoreValue), \(viewModel.soloLives) lives left"
                : "Score \(viewModel.localScoreValue)")
            .accessibilityIdentifier("starSnatch.scoreBadge")
        }
        .frame(height: 46)
    }

    // MARK: - Compact 2–8P Live Duel Ticker

    private var multiplayerRosterTicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(viewModel.standings) { player in
                    let isLocal = player.playerId == viewModel.localPlayerId
                    let trimmed = player.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let name = trimmed.isEmpty ? "Player" : trimmed

                    HStack(spacing: 6) {
                        Image(uiImage: CharacterPortraitCache.portrait(for: player.character))
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 24, height: 24)
                            .background(player.character.primaryColor.opacity(0.26), in: Circle())
                            .overlay(
                                Circle().strokeBorder(
                                    player.fouledCurrentRound ? ArcadeTheme.coral : player.character.primaryColor,
                                    lineWidth: 1.4
                                )
                            )
                            .opacity(player.isConnected ? 1.0 : 0.42)

                        Text(name)
                            .font(.system(size: 11.5, weight: isLocal ? .bold : .semibold))
                            .foregroundStyle(player.isConnected ? ArcadeTheme.stageWhite : ArcadeTheme.textTertiary)
                            .lineLimit(1)
                            .frame(maxWidth: 68, alignment: .leading)

                        if !player.isConnected {
                            Text("OUT")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(ArcadeTheme.textTertiary)
                        } else if player.fouledCurrentRound {
                            Text("FOUL")
                                .font(.system(size: 11, weight: .black))
                                .foregroundStyle(Color(hex: 0xFCA5A5))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(ArcadeTheme.coral.opacity(0.24), in: Capsule())
                        } else {
                            Text("\(player.score)")
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(ArcadeTheme.gold)
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 38)
                    .background(
                        (isLocal ? Color(hex: 0x2B1B47, alpha: 0.92) : Color(hex: 0x160E27, alpha: 0.82)),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            player.fouledCurrentRound
                                ? ArcadeTheme.coral.opacity(0.62)
                                : (isLocal ? twilightAccent.opacity(0.62) : Color.white.opacity(0.14)),
                            lineWidth: 1
                        )
                    )
                }
            }
            .padding(.horizontal, 2)
        }
    }

    // MARK: - Animated Twilight Courtyard Stage

    private func courtyardStage(isCompact: Bool) -> some View {
        let borderTint: Color = {
            switch viewModel.phase {
            case .cueLive:
                return ArcadeTheme.gold.opacity(0.85)
            case .hitStop:
                return ArcadeTheme.stageWhite.opacity(0.95)
            case .roundReveal:
                if let banner = viewModel.revealBanner {
                    return banner.isPositive ? ArcadeTheme.gold.opacity(0.55) : ArcadeTheme.coral.opacity(0.50)
                }
                return Color.white.opacity(0.16)
            default:
                return viewModel.localFouledThisRound ? ArcadeTheme.coral.opacity(0.55) : Color.white.opacity(0.16)
            }
        }()

        return ZStack(alignment: .top) {
            TimelineView(.animation(minimumInterval: timelineInterval, paused: isTimelinePaused)) { _ in
                let nowSec = effectiveNowSeconds()
                let elapsedSec = max(0.0, nowSec - viewModel.roundLocalStartSeconds)
                let staged = stagedFighters()

                Canvas { context, size in
                    drawTwilightScene(
                        context: &context,
                        size: size,
                        nowSec: isMotionPaused ? 0.0 : nowSec,
                        elapsedSec: isQuiesced ? 0.25 : elapsedSec,
                        fighters: staged
                    )
                }
            }

            // Quiet contextual top tag inside the twilight sky
            if viewModel.phase == .standoff || viewModel.phase == .cueLive {
                stageStatusTag
                    .padding(.top, isCompact ? 10 : 14)
                    .allowsHitTesting(false)
            }

            // Reaction readout & verdict overlay anchored in the open upper sky band
            if (viewModel.phase == .roundReveal || viewModel.phase == .hitStop),
               let banner = viewModel.revealBanner {
                revealOverlay(banner: banner, isCompact: isCompact)
                    .padding(.top, isCompact ? 12 : 20)
                    .padding(.horizontal, 14)
                    .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(borderTint, lineWidth: viewModel.phase == .cueLive ? 2.0 : 1.1)
        )
        .shadow(
            color: (viewModel.phase == .cueLive ? ArcadeTheme.gold.opacity(0.28) : Color.black.opacity(0.42)),
            radius: 18,
            y: 8
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stageAccessibilityDescription)
        .accessibilityIdentifier("starSnatch.stage")
    }

    @ViewBuilder
    private var stageStatusTag: some View {
        if let foulCallout = viewModel.latestFoulCallout {
            HStack(spacing: 5) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .bold))
                Text(foulCallout)
                    .font(.system(size: 12, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .foregroundStyle(Color(hex: 0xFECACA))
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(Color(hex: 0x45121B, alpha: 0.88), in: Capsule())
            .overlay(Capsule().strokeBorder(ArcadeTheme.coral.opacity(0.55), lineWidth: 1))
        } else if viewModel.isSolo {
            HStack(spacing: 5) {
                Image(systemName: "timer")
                    .font(.system(size: 11, weight: .semibold))
                Text("Beat \(viewModel.soloCurrentTargetWindowMs) ms")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
            }
            .foregroundStyle(viewModel.phase == .cueLive ? ArcadeTheme.inkOnGold : Color(hex: 0xE2D9F3))
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(
                (viewModel.phase == .cueLive ? ArcadeTheme.gold : Color(hex: 0x160D28, alpha: 0.72)),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    (viewModel.phase == .cueLive ? Color.white.opacity(0.55) : twilightAccent.opacity(0.32)),
                    lineWidth: 1
                )
            )
        } else if viewModel.currentRound?.isFinalMultiplier == true {
            Text("Final duel · 1.5× points")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(ArcadeTheme.gold)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Color(hex: 0x1C122A, alpha: 0.80), in: Capsule())
                .overlay(Capsule().strokeBorder(ArcadeTheme.gold.opacity(0.45), lineWidth: 1))
        }
    }

    private func revealOverlay(banner: SnatchRevealBanner, isCompact: Bool) -> some View {
        VStack(spacing: 3) {
            if let reactionMs = banner.reactionMs {
                Text("\(reactionMs) ms")
                    .font(.system(size: isCompact ? 42 : 50, weight: .black))
                    .fontWidth(.condensed)
                    .monospacedDigit()
                    .foregroundStyle(banner.isPositive ? ArcadeTheme.gold : ArcadeTheme.stageWhite)
                    .shadow(color: Color.black.opacity(0.60), radius: 10, y: 4)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            Text(banner.headline)
                .font(.system(size: isCompact ? 20 : 23, weight: .black))
                .fontWidth(.condensed)
                .foregroundStyle(banner.isPositive ? ArcadeTheme.stageWhite : Color(hex: 0xFECACA))
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            Text(banner.detail)
                .font(.system(size: 12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color(hex: 0xDDD6E8))
                .lineLimit(1)
                .minimumScaleFactor(0.82)

            if let runnerLine = banner.runnerUpLine {
                Text(runnerLine)
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color(hex: 0xC4B5FD))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .padding(.top, 1)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, isCompact ? 9 : 12)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(hex: 0x10091E, alpha: 0.80))
                .shadow(color: Color.black.opacity(0.45), radius: 16, y: 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    (banner.isPositive ? ArcadeTheme.gold : ArcadeTheme.coral).opacity(0.46),
                    lineWidth: 1.1
                )
        )
    }

    private var betweenDuelCallout: some View {
        VStack(spacing: 4) {
            Text(viewModel.isSolo ? "Round \(viewModel.roundIndex + 1)" : "Duel \(viewModel.roundIndex + 1)")
                .font(.system(size: 32, weight: .black))
                .fontWidth(.condensed)
                .monospacedDigit()
                .foregroundStyle(ArcadeTheme.stageWhite)
            if viewModel.isSolo {
                Text("Dome shuts in \(viewModel.soloCurrentTargetWindowMs) ms")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color(hex: 0xD8CFF0))
            } else if viewModel.currentRound?.isFinalMultiplier == true {
                Text("Final duel · 1.5× points")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(ArcadeTheme.gold)
            }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(hex: 0x140B24, alpha: 0.90))
                .shadow(color: Color.black.opacity(0.45), radius: 20, y: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(twilightAccent.opacity(0.44), lineWidth: 1.1)
        )
    }

    // MARK: - 0ms Touch-Down Grab Pad

    private func snatchTapPad(isCompact: Bool) -> some View {
        let appearance = tapPadAppearance()
        let activeScale: CGFloat = (!isMotionPaused && isPadPressed && appearance.isInteractive) ? 0.978 : 1.0

        let touchDownGesture = DragGesture(minimumDistance: 0)
            .updating($isPadPressed) { _, state, _ in
                state = true
            }
            .onChanged { _ in
                guard !padTouchLatched else { return }
                padTouchLatched = true
                viewModel.handleTapDown()
            }
            .onEnded { _ in
                padTouchLatched = false
            }

        return ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [appearance.topColor, appearance.bottomColor],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(color: appearance.shadowColor, radius: isPadPressed ? 8 : 18, y: isPadPressed ? 2 : 7)

            // Subtle inner focus ring guiding the thumb without adding hard 3D offset lips
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .strokeBorder(appearance.innerRingColor, lineWidth: viewModel.phase == .cueLive ? 1.8 : 1.0)
                .padding(9)

            VStack(spacing: isCompact ? 6 : 8) {
                Image(systemName: appearance.symbolName)
                    .font(.system(size: isCompact ? 30 : 36, weight: .bold))
                    .foregroundStyle(appearance.iconColor)

                Text(appearance.title)
                    .font(.system(size: isCompact ? 34 : 40, weight: .black))
                    .fontWidth(.condensed)
                    .tracking(viewModel.phase == .cueLive ? 0.8 : 0.0)
                    .monospacedDigit()
                    .foregroundStyle(appearance.titleColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(appearance.subtitle)
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(appearance.subtitleColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .padding(.horizontal, 20)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(appearance.borderColor, lineWidth: viewModel.phase == .cueLive ? 2.2 : 1.2)
        )
        .scaleEffect(activeScale)
        .animation(isMotionPaused ? nil : .easeOut(duration: 0.09), value: isPadPressed)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .gesture(touchDownGesture)
        .defersSystemGestures(on: .bottom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(appearance.title)
        .accessibilityHint(appearance.subtitle)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            viewModel.handleTapDown()
        }
        .accessibilityIdentifier("starSnatch.tapPad")
    }

    private struct TapPadAppearance {
        let topColor: Color
        let bottomColor: Color
        let borderColor: Color
        let innerRingColor: Color
        let shadowColor: Color
        let symbolName: String
        let iconColor: Color
        let title: String
        let titleColor: Color
        let subtitle: String
        let subtitleColor: Color
        let isInteractive: Bool
    }

    private func tapPadAppearance() -> TapPadAppearance {
        if viewModel.localFouledThisRound && (viewModel.phase == .standoff || viewModel.phase == .cueLive) {
            return TapPadAppearance(
                topColor: Color(hex: 0x351420),
                bottomColor: Color(hex: 0x200C14),
                borderColor: ArcadeTheme.coral.opacity(0.58),
                innerRingColor: ArcadeTheme.coral.opacity(0.22),
                shadowColor: Color.black.opacity(0.36),
                symbolName: "hand.raised.slash.fill",
                iconColor: Color(hex: 0xFCA5A5),
                title: "Fouled",
                titleColor: Color(hex: 0xFEE2E2),
                subtitle: "Locked out this duel · -50 pts",
                subtitleColor: Color(hex: 0xF5B5BC),
                isInteractive: false
            )
        }

        if viewModel.localClaimedThisRound && viewModel.phase == .cueLive {
            let msLabel = viewModel.localPendingReactionMs.map { "\($0) ms" } ?? "Locked"
            return TapPadAppearance(
                topColor: Color(hex: 0x11362A),
                bottomColor: Color(hex: 0x0B221B),
                borderColor: ArcadeTheme.mint.opacity(0.75),
                innerRingColor: ArcadeTheme.mint.opacity(0.28),
                shadowColor: ArcadeTheme.mint.opacity(0.20),
                symbolName: "checkmark.circle.fill",
                iconColor: ArcadeTheme.mint,
                title: msLabel,
                titleColor: ArcadeTheme.stageWhite,
                subtitle: "Checking photo finish…",
                subtitleColor: Color(hex: 0xB7EBD0),
                isInteractive: false
            )
        }

        switch viewModel.phase {
        case .cueLive:
            return TapPadAppearance(
                topColor: Color(hex: 0xFFD452),
                bottomColor: Color(hex: 0xF5A514),
                borderColor: ArcadeTheme.stageWhite,
                innerRingColor: Color.white.opacity(0.48),
                shadowColor: ArcadeTheme.gold.opacity(0.44),
                symbolName: "bell.fill",
                iconColor: ArcadeTheme.inkOnGold,
                title: "SNATCH!",
                titleColor: ArcadeTheme.inkOnGold,
                subtitle: viewModel.isSolo ? "Tap before \(viewModel.soloCurrentTargetWindowMs) ms" : "Tap now!",
                subtitleColor: Color(hex: 0x2E1D03),
                isInteractive: true
            )
        case .standoff:
            let hasFeints = !(viewModel.currentRound?.feints.isEmpty ?? true)
            let subtitle: String
            if viewModel.config.difficulty >= 2 {
                subtitle = "Watch for double fake-outs"
            } else if hasFeints || viewModel.roundIndex >= 1 {
                subtitle = "Ignore decoys · tap on the gold bell"
            } else {
                subtitle = "Wait for the gold bell to drop"
            }
            return TapPadAppearance(
                topColor: Color(hex: 0x22153A),
                bottomColor: Color(hex: 0x150D25),
                borderColor: twilightAccent.opacity(0.42),
                innerRingColor: twilightAccent.opacity(0.18),
                shadowColor: Color.black.opacity(0.42),
                symbolName: "hand.raised.fill",
                iconColor: Color(hex: 0xDDD6FE),
                title: "Hold…",
                titleColor: ArcadeTheme.stageWhite,
                subtitle: subtitle,
                subtitleColor: Color(hex: 0xC6BBD9),
                isInteractive: true
            )
        case .hitStop, .roundReveal:
            let winnerWon = viewModel.revealBanner?.isPositive == true
            return TapPadAppearance(
                topColor: winnerWon ? Color(hex: 0x282112) : Color(hex: 0x1B132B),
                bottomColor: winnerWon ? Color(hex: 0x17120A) : Color(hex: 0x120C1E),
                borderColor: (winnerWon ? ArcadeTheme.gold : Color.white).opacity(0.24),
                innerRingColor: Color.white.opacity(0.08),
                shadowColor: Color.black.opacity(0.32),
                symbolName: winnerWon ? "star.fill" : "clock.arrow.circlepath",
                iconColor: winnerWon ? ArcadeTheme.gold : Color(hex: 0xC6BBD9),
                title: winnerWon ? "Clean grab" : "Resetting",
                titleColor: ArcadeTheme.stageWhite,
                subtitle: viewModel.isSolo && viewModel.soloLives <= 0 ? "Final tally coming up…" : "Get ready for the next duel",
                subtitleColor: Color(hex: 0xC6BBD9),
                isInteractive: false
            )
        case .readyLeadIn, .finished:
            return TapPadAppearance(
                topColor: Color(hex: 0x1B122D),
                bottomColor: Color(hex: 0x120B1F),
                borderColor: Color.white.opacity(0.16),
                innerRingColor: Color.white.opacity(0.08),
                shadowColor: Color.black.opacity(0.30),
                symbolName: "star.circle.fill",
                iconColor: twilightAccent,
                title: "Get ready",
                titleColor: ArcadeTheme.stageWhite,
                subtitle: "Rest your thumb here",
                subtitleColor: Color(hex: 0xC6BBD9),
                isInteractive: false
            )
        }
    }

    // MARK: - Overlays

    private var soloPauseOverlay: some View {
        ZStack {
            Color.black.opacity(0.68).ignoresSafeArea()
            VStack(spacing: 14) {
                Text("Paused")
                    .font(.system(size: 28, weight: .black))
                    .fontWidth(.condensed)
                    .foregroundStyle(ArcadeTheme.stageWhite)
                Text("Round \(viewModel.roundIndex + 1) clock is held steady.")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    viewModel.resumeSolo()
                } label: {
                    Text("Resume")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(ArcadeTheme.stageInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                }
                .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 13))
            }
            .padding(24)
            .frame(maxWidth: 280)
            .consolePanel(cornerRadius: 22, fill: ArcadeTheme.surfaceRaised, borderColor: twilightAccent.opacity(0.36))
        }
    }

    private func disconnectOverlay(message: String) -> some View {
        ZStack {
            Color.black.opacity(0.72).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(ArcadeTheme.gold)
                Text(message)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .multilineTextAlignment(.center)
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    viewModel.leaveMatch()
                    onExit()
                } label: {
                    Text("Back to Room")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(ArcadeTheme.stageInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                }
                .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 13))
            }
            .padding(24)
            .frame(maxWidth: 290)
            .consolePanel(cornerRadius: 22, fill: ArcadeTheme.surfaceRaised)
        }
    }

    // MARK: - Stage Fighter Projection (Max 4 Articulated Sprites on Deck)

    private struct StagedFighter {
        let playerId: String
        let character: PlayableCharacter
        let isLocal: Bool
        let fouled: Bool
        let homeXRatio: CGFloat
        let facingRight: Bool
        let scaleMultiplier: CGFloat
    }

    private func stagedFighters() -> [StagedFighter] {
        if viewModel.isSolo {
            return [
                StagedFighter(
                    playerId: viewModel.localPlayerId,
                    character: viewModel.localCharacter,
                    isLocal: true,
                    fouled: viewModel.localFouledThisRound,
                    homeXRatio: 0.25,
                    facingRight: true,
                    scaleMultiplier: 1.06
                )
            ]
        }

        var ordered: [SnatchPlayerScore] = []
        if let local = viewModel.standings.first(where: { $0.playerId == viewModel.localPlayerId }) {
            ordered.append(local)
        }
        let rivals = viewModel.standings.filter { $0.playerId != viewModel.localPlayerId && $0.isConnected }
        let offline = viewModel.standings.filter { $0.playerId != viewModel.localPlayerId && !$0.isConnected }
        for entry in (rivals + offline) where ordered.count < 4 {
            ordered.append(entry)
        }

        // If the round winner wasn't in the top 3 rivals of a 5–8P match, swap them into slot 1 so their dash plays.
        if let winnerId = viewModel.revealBanner?.winnerPlayerId,
           !ordered.contains(where: { $0.playerId == winnerId }),
           let winnerEntry = viewModel.standings.first(where: { $0.playerId == winnerId }),
           ordered.count >= 2 {
            ordered[1] = winnerEntry
        }

        let slots: [(x: CGFloat, facingRight: Bool, scale: CGFloat)] = [
            (0.24, true, 1.00),
            (0.76, false, 1.00),
            (0.88, false, 0.84),
            (0.12, true, 0.84)
        ]

        return ordered.enumerated().map { idx, player in
            let slot = slots[min(idx, slots.count - 1)]
            return StagedFighter(
                playerId: player.playerId,
                character: player.character,
                isLocal: player.playerId == viewModel.localPlayerId,
                fouled: player.fouledCurrentRound,
                homeXRatio: slot.x,
                facingRight: slot.facingRight,
                scaleMultiplier: slot.scale
            )
        }
    }

    private func effectiveNowSeconds() -> Double {
        if let pausedAt = viewModel.pausedAtSeconds {
            return pausedAt
        }
        if viewModel.phase == .hitStop, let frozen = viewModel.hitStopFrozenElapsedSeconds {
            return viewModel.roundLocalStartSeconds + frozen
        }
        return MonotonicClock.nowSeconds()
    }

    private var stageAccessibilityDescription: String {
        switch viewModel.phase {
        case .readyLeadIn:
            return "Star Snatch arena. Starting countdown."
        case .standoff:
            return "Star Snatch standoff. Wait for the golden crown bell."
        case .cueLive:
            return "Golden crown bell is live! Tap the grab pad now."
        case .hitStop, .roundReveal:
            if let banner = viewModel.revealBanner {
                let msText = banner.reactionMs.map { " \($0) milliseconds." } ?? ""
                return "\(banner.headline).\(msText) \(banner.detail)."
            }
            return "Duel round finished."
        case .finished:
            return "Star Snatch finished."
        }
    }

    // MARK: - Procedural Twilight Courtyard Canvas Renderer

    private func drawTwilightScene(
        context: inout GraphicsContext,
        size: CGSize,
        nowSec: Double,
        elapsedSec: Double,
        fighters: [StagedFighter]
    ) {
        let w = size.width
        let h = size.height
        let centerX = w * 0.50
        let floorY = h * 0.80
        let elapsedMs = Int((elapsedSec * 1000.0).rounded())
        let cueDelaySec = Double(viewModel.currentRound?.cueDelayMs ?? 2_800) / 1000.0
        let afterCueSec = max(0.0, elapsedSec - cueDelaySec)
        let isCueGold = viewModel.phase == .cueLive
            || (viewModel.phase == .hitStop)
            || (viewModel.phase == .roundReveal && viewModel.revealBanner?.isPositive == true)
        let revealAge = (viewModel.phase == .roundReveal)
            ? max(0.0, (isMotionPaused ? 0.35 : nowSec - viewModel.revealStartedAtSeconds))
            : 0.0

        // 1. Twilight gradient sky + layered soft ambient moon glow (no conic starburst rays)
        let skyTop = isCueGold ? Color(hex: 0x3A214A) : Color(hex: 0x26133F)
        let skyMid = isCueGold ? Color(hex: 0x2A1739) : Color(hex: 0x1A0F2E)
        let skyLow = Color(hex: 0x120B20)
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(
                Gradient(colors: [skyTop, skyMid, skyLow]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: floorY)
            )
        )

        let moonCenter = CGPoint(x: w * 0.78, y: h * 0.21)
        let moonR = min(w, h) * 0.082
        context.fill(
            Path(ellipseIn: CGRect(x: moonCenter.x - moonR * 3.0, y: moonCenter.y - moonR * 3.0, width: moonR * 6.0, height: moonR * 6.0)),
            with: .radialGradient(
                Gradient(colors: [Color(hex: 0xF5E9FF, alpha: 0.24), Color(hex: 0xA78BFA, alpha: 0.06), .clear]),
                center: moonCenter,
                startRadius: moonR * 0.4,
                endRadius: moonR * 3.0
            )
        )
        context.fill(
            Path(ellipseIn: CGRect(x: moonCenter.x - moonR, y: moonCenter.y - moonR, width: moonR * 2, height: moonR * 2)),
            with: .radialGradient(
                Gradient(colors: [Color(hex: 0xFFFDF7), Color(hex: 0xEADDFB)]),
                center: CGPoint(x: moonCenter.x - moonR * 0.2, y: moonCenter.y - moonR * 0.2),
                startRadius: 1,
                endRadius: moonR * 1.15
            )
        )

        // 2. Pinpoint twilight star field
        for i in 0..<22 {
            let hx = Double((i &* 1_973 &+ 419) % 997) / 997.0
            let hy = Double((i &* 3_571 &+ 127) % 991) / 991.0
            let sx = w * (0.04 + CGFloat(hx) * 0.92)
            let sy = floorY * (0.06 + CGFloat(hy) * 0.56)
            let twinkle = isMotionPaused ? 0.55 : (0.35 + 0.45 * abs(sin(nowSec * (1.2 + Double(i % 4) * 0.35) + Double(i))))
            let dotR: CGFloat = (i % 5 == 0) ? 1.7 : 1.1
            context.fill(
                Path(ellipseIn: CGRect(x: sx - dotR, y: sy - dotR, width: dotR * 2, height: dotR * 2)),
                with: .color(Color(hex: 0xF5EEFF).opacity(twinkle))
            )
        }

        // 3. Layered distant canyon silhouette ridges
        let drift = isMotionPaused ? CGFloat(0) : CGFloat(sin(nowSec * 0.18) * 3.0)
        drawMountainBand(
            context: &context,
            width: w,
            baseY: floorY,
            peaks: [(0.0, 0.57), (0.16, 0.46), (0.34, 0.53), (0.52, 0.43), (0.71, 0.51), (0.87, 0.44), (1.0, 0.54)],
            color: Color(hex: 0x2B1747, alpha: 0.72),
            offsetX: drift * 0.4
        )
        drawMountainBand(
            context: &context,
            width: w,
            baseY: floorY,
            peaks: [(0.0, 0.66), (0.20, 0.56), (0.38, 0.63), (0.56, 0.59), (0.76, 0.54), (0.92, 0.61), (1.0, 0.65)],
            color: Color(hex: 0x1D1032, alpha: 0.90),
            offsetX: -drift * 0.7
        )

        // 4. Hanging festival lantern cord strung softly across upper foreground corners
        drawPaperLanterns(context: &context, width: w, height: h, nowSec: nowSec, isCueGold: isCueGold)

        // 5. Drifting warm amber bokeh embers
        for i in 0..<9 {
            let seedF = Double(i) * 1.73
            let speed = 0.055 + Double(i % 3) * 0.022
            let cycle = isMotionPaused ? Double(i) / 9.0 : (nowSec * speed + Double(i) * 0.17).truncatingRemainder(dividingBy: 1.0)
            let ex = w * CGFloat(0.10 + (Double((i &* 431) % 100) / 100.0) * 0.80) + CGFloat(sin(nowSec * 0.9 + seedF) * 8.0)
            let ey = floorY * CGFloat(0.95 - cycle * 0.72)
            let alpha = sin(cycle * .pi) * (isCueGold ? 0.52 : 0.28)
            let r: CGFloat = 2.0 + CGFloat(i % 3) * 1.2
            context.fill(
                Path(ellipseIn: CGRect(x: ex - r, y: ey - r, width: r * 2, height: r * 2)),
                with: .color((isCueGold ? ArcadeTheme.gold : Color(hex: 0xFDBA74)).opacity(alpha))
            )
        }

        // 6. Soft vertical overhead spotlight wash (with subtle Hard difficulty tension flicker)
        var flickerDim = 1.0
        if viewModel.phase == .standoff,
           let flickerMs = viewModel.spotlightFlickerMs,
           abs(elapsedMs - flickerMs) < 75 {
            flickerDim = 0.36
        }
        let beamTopHalf = w * (isCueGold ? 0.14 : 0.09)
        let beamBotHalf = w * (isCueGold ? 0.36 : 0.23)
        var beam = Path()
        beam.move(to: CGPoint(x: centerX - beamTopHalf, y: 0))
        beam.addLine(to: CGPoint(x: centerX + beamTopHalf, y: 0))
        beam.addLine(to: CGPoint(x: centerX + beamBotHalf, y: floorY + 12))
        beam.addLine(to: CGPoint(x: centerX - beamBotHalf, y: floorY + 12))
        beam.closeSubpath()
        context.fill(
            beam,
            with: .linearGradient(
                Gradient(colors: [
                    (isCueGold ? Color(hex: 0xFFE074) : Color(hex: 0xD8CCFF)).opacity((isCueGold ? 0.38 : 0.15) * flickerDim),
                    (isCueGold ? ArcadeTheme.gold : twilightAccent).opacity((isCueGold ? 0.16 : 0.06) * flickerDim),
                    .clear
                ]),
                startPoint: CGPoint(x: centerX, y: 0),
                endPoint: CGPoint(x: centerX, y: floorY + 12)
            )
        )

        // 7. Courtyard obsidian timber deck floor + hairline seam lines
        let deckRect = CGRect(x: 0, y: floorY, width: w, height: h - floorY)
        context.fill(
            Path(deckRect),
            with: .linearGradient(
                Gradient(colors: [Color(hex: 0x241935), Color(hex: 0x150F21), Color(hex: 0x0E0A17)]),
                startPoint: CGPoint(x: 0, y: floorY),
                endPoint: CGPoint(x: 0, y: h)
            )
        )
        var rimLine = Path()
        rimLine.move(to: CGPoint(x: 0, y: floorY))
        rimLine.addLine(to: CGPoint(x: w, y: floorY))
        context.stroke(
            rimLine,
            with: .color((isCueGold ? ArcadeTheme.gold : twilightAccent).opacity(isCueGold ? 0.62 : 0.28)),
            lineWidth: 1.4
        )
        for col in -3...3 {
            var plank = Path()
            plank.move(to: CGPoint(x: centerX + CGFloat(col) * w * 0.14, y: floorY))
            plank.addLine(to: CGPoint(x: centerX + CGFloat(col) * w * 0.21, y: h))
            context.stroke(plank, with: .color(Color.white.opacity(0.05)), lineWidth: 1)
        }

        // Soft pool lighting across deck floor directly below pedestal
        let poolW = w * (isCueGold ? 0.60 : 0.40)
        let poolH: CGFloat = 24
        context.fill(
            Path(ellipseIn: CGRect(x: centerX - poolW * 0.5, y: floorY - poolH * 0.30, width: poolW, height: poolH)),
            with: .radialGradient(
                Gradient(colors: [
                    (isCueGold ? ArcadeTheme.gold : twilightAccent).opacity((isCueGold ? 0.36 : 0.18) * flickerDim),
                    .clear
                ]),
                center: CGPoint(x: centerX, y: floorY + poolH * 0.20),
                startRadius: 4,
                endRadius: poolW * 0.52
            )
        )

        // 8. Center carved pedestal
        let pedW = min(92, w * 0.24)
        let pedH = min(38, h * 0.13)
        let pedTopY = floorY - pedH + 4
        drawPedestal(context: &context, centerX: centerX, topY: pedTopY, width: pedW, height: pedH, isCueGold: isCueGold)

        // 9. Active prize, decoy fake-out, veiled glass cloche, and solo Clockwork Brass Dome
        let prizeCenter = CGPoint(x: centerX, y: pedTopY - 25)
        let activeFeintInfo = (viewModel.phase == .standoff)
            ? viewModel.currentRound.flatMap { StarSnatchEngine.activeFeint(in: $0, atElapsedMs: elapsedMs) }
            : nil
        let showTrueBell = viewModel.phase == .cueLive
            || viewModel.phase == .hitStop
            || (viewModel.phase == .roundReveal && viewModel.revealBanner?.isFoul == false)

        if showTrueBell {
            // Layered soft radial gold glow halo behind bell (strictly no hard ray wedges)
            let pulse = isMotionPaused ? 1.0 : (1.0 + 0.08 * sin(afterCueSec * 20.0))
            let haloR = CGFloat(66.0 * pulse)
            context.fill(
                Path(ellipseIn: CGRect(x: prizeCenter.x - haloR, y: prizeCenter.y - haloR, width: haloR * 2, height: haloR * 2)),
                with: .radialGradient(
                    Gradient(colors: [Color.white.opacity(0.68), ArcadeTheme.gold.opacity(0.42), .clear]),
                    center: prizeCenter,
                    startRadius: 4,
                    endRadius: haloR
                )
            )
            // Expanding golden halo ring upon drop
            let ringProg = DeterministicMath.clamp(afterCueSec / 0.42, min: 0.0, max: 1.0)
            if ringProg < 1.0 {
                let rr = 22 + CGFloat(ringProg) * 62
                context.stroke(
                    Path(ellipseIn: CGRect(x: prizeCenter.x - rr, y: prizeCenter.y - rr, width: rr * 2, height: rr * 2)),
                    with: .color(Color(hex: 0xFFE58F).opacity((1.0 - ringProg) * 0.85)),
                    lineWidth: max(1.0, CGFloat(1.0 - ringProg) * 3.5)
                )
            }

            let dropBounce = isMotionPaused ? 0.0 : exp(-afterCueSec * 14.0) * cos(afterCueSec * 36.0) * 10.0
            let bellCenter = CGPoint(x: prizeCenter.x, y: prizeCenter.y - CGFloat(abs(dropBounce)))
            drawGoldenCrownBell(context: &context, center: bellCenter, radius: 22, sway: isMotionPaused ? 0 : sin(afterCueSec * 24.0) * 0.14)

            // Shattering translucent glass-diamond cloche shards
            drawGlassShards(context: &context, origin: prizeCenter, progress: DeterministicMath.clamp(afterCueSec / 0.56, min: 0.0, max: 1.0))

            // Solo inanimate Clockwork Brass Dome lowering across the target reaction window
            if viewModel.isSolo {
                let windowSec = max(0.05, Double(viewModel.soloCurrentTargetWindowMs) / 1000.0)
                let isMissedDome = viewModel.phase == .roundReveal && viewModel.revealBanner?.isPositive == false && viewModel.revealBanner?.isFoul == false
                let closeProgress: Double
                if isMissedDome {
                    closeProgress = 1.0
                } else {
                    closeProgress = DeterministicMath.clamp(afterCueSec / windowSec, min: 0.0, max: 1.0)
                }
                drawClockworkBrassDome(
                    context: &context,
                    pedestalCenterX: centerX,
                    pedestalTopY: pedTopY,
                    width: pedW * 0.90,
                    closeProgress: closeProgress
                )
                if isMissedDome && revealAge < 0.48 {
                    let puffP = revealAge / 0.48
                    CharacterSpriteRenderer.drawDustPuff(
                        context: &context,
                        center: CGPoint(x: centerX - pedW * 0.34 - CGFloat(puffP) * 14, y: pedTopY - 2),
                        radius: 10 + CGFloat(puffP) * 5,
                        color: Color(hex: 0xE5D7B8),
                        alpha: (1.0 - puffP) * 0.72
                    )
                    CharacterSpriteRenderer.drawDustPuff(
                        context: &context,
                        center: CGPoint(x: centerX + pedW * 0.34 + CGFloat(puffP) * 14, y: pedTopY - 2),
                        radius: 10 + CGFloat(puffP) * 5,
                        color: Color(hex: 0xE5D7B8),
                        alpha: (1.0 - puffP) * 0.72
                    )
                }
            }
        } else if let (feint, progress) = activeFeintInfo {
            let pop = sin(min(1.0, progress) * .pi)
            let lift = CGFloat(pow(pop, 0.45))
            let decoyCenter = CGPoint(x: centerX, y: pedTopY - 20 * lift - 6)
            drawDecoyFeint(context: &context, kind: feint.decoyKind, center: decoyCenter, scale: 0.78 + 0.24 * lift, alpha: Double(min(1.0, lift * 1.15)))
            drawGlassCloche(context: &context, centerX: centerX, baseY: pedTopY - 28 * lift, width: pedW * 0.80, height: 50, alpha: 0.46)
        } else {
            // Intact veiled glass cloche gently vibrating during standoff suspense
            let rattleX: CGFloat
            if viewModel.phase == .roundReveal && viewModel.revealBanner?.isFoul == true && revealAge < 0.36 && !isMotionPaused {
                rattleX = CGFloat(sin(revealAge * 58.0) * (1.0 - revealAge / 0.36) * 5.0)
            } else {
                rattleX = 0
            }
            let silhouetteAlpha = 0.24 + (isMotionPaused ? 0 : 0.08 * sin(nowSec * 3.4))
            CharacterSpriteRenderer.drawCartoonStar(
                context: &context,
                center: CGPoint(x: prizeCenter.x + rattleX, y: prizeCenter.y + 4),
                outerRadius: 12,
                rotation: 0,
                fill: Color(hex: 0xA78BFA).opacity(silhouetteAlpha),
                stroke: Color(hex: 0x2E1A4A).opacity(silhouetteAlpha)
            )
            drawGlassCloche(context: &context, centerX: centerX + rattleX, baseY: pedTopY, width: pedW * 0.80, height: 52, alpha: 0.86 * flickerDim)
        }

        // 10. Articulated full-body fighters + winner motion smear dash + hit-stop bursts
        let baseScale = min(0.98, max(0.68, min(w, h * 1.15) / 315.0))
        let winnerId = (viewModel.phase == .hitStop || viewModel.phase == .roundReveal) ? viewModel.revealBanner?.winnerPlayerId : nil
        let dashT: CGFloat = {
            if viewModel.phase == .hitStop { return 0.92 }
            if viewModel.phase == .roundReveal { return CGFloat(min(1.0, 0.78 + revealAge * 1.4)) }
            return 0.0
        }()

        for fighter in fighters {
            let homeX = w * fighter.homeXRatio
            let isWinner = (fighter.playerId == winnerId)
            let isLoserOnWin = (winnerId != nil && !isWinner)
            let spriteScale = baseScale * fighter.scaleMultiplier

            let footX: CGFloat
            let pose: CharacterAnimPose
            var altitude: CGFloat = 0
            var squash: Double = 0

            if isWinner {
                let targetX = centerX + (fighter.facingRight ? -(pedW * 0.58) : (pedW * 0.58))
                footX = homeX + (targetX - homeX) * dashT
                pose = (viewModel.phase == .hitStop) ? .jumping : .celebrating
                altitude = (viewModel.phase == .hitStop) ? 10 : 0

                // Tapered crescent dash smear streaking from stance to the pedestal
                let smearAlpha = (viewModel.phase == .hitStop) ? 0.94 : max(0.0, 1.0 - revealAge / 0.34)
                if smearAlpha > 0.02 {
                    let midX = (homeX + footX) * 0.5
                    let smearCenter = CGPoint(x: midX, y: floorY - 12 * spriteScale)
                    let spanR = max(24, abs(footX - homeX) * 0.56)
                    CharacterSpriteRenderer.drawMotionSmearArc(
                        context: &context,
                        center: smearCenter,
                        radius: spanR,
                        tailAngle: fighter.facingRight ? (.pi * 0.92) : (.pi * 0.08),
                        leadAngle: fighter.facingRight ? (.pi * 0.22) : (.pi * 0.78),
                        maxThickness: 18 * spriteScale,
                        outerColor: ArcadeTheme.gold,
                        coreColor: .white,
                        alpha: smearAlpha
                    )
                }
            } else if fighter.fouled || isLoserOnWin {
                let bump = fighter.fouled ? CGFloat(14) : CGFloat(-10)
                footX = homeX + (fighter.facingRight ? bump : -bump)
                pose = .squished
                squash = 0.75
            } else if viewModel.phase == .standoff || viewModel.phase == .cueLive {
                footX = homeX
                pose = .pushing
                squash = isMotionPaused ? 0.14 : (0.12 + 0.09 * sin(nowSec * (viewModel.phase == .cueLive ? 14.0 : 4.2)))
            } else {
                footX = homeX
                pose = .idle
            }

            CharacterSpriteRenderer.drawFullBody(
                context: &context,
                character: fighter.character,
                footPoint: CGPoint(x: footX, y: floorY + 2),
                scale: spriteScale,
                facingRight: fighter.facingRight,
                pose: pose,
                time: isMotionPaused ? 0.0 : nowSec,
                altitude: altitude,
                landingSquash: squash
            )

            // Crisp comedic dust puff when a character fouls
            if fighter.fouled {
                let puffBob = isMotionPaused ? CGFloat(0) : CGFloat(sin(nowSec * 5.0) * 2.0)
                CharacterSpriteRenderer.drawDustPuff(
                    context: &context,
                    center: CGPoint(x: footX + (fighter.facingRight ? 16 : -16), y: floorY - 4 + puffBob),
                    radius: 10 * spriteScale,
                    color: Color(hex: 0xDDD6FE),
                    alpha: 0.58
                )
            }

            // Quiet ground hairline dot marking the local player in multiplayer crowds
            if fighter.isLocal && !viewModel.isSolo {
                let dotRect = CGRect(x: footX - 11, y: floorY + 12, width: 22, height: 4)
                context.fill(Path(roundedRect: dotRect, cornerRadius: 2), with: .color(ArcadeTheme.gold.opacity(0.90)))
            }
        }

        // 11. Hit-stop impact flash + celebratory bursts centered on the snatched bell
        if winnerId != nil {
            if viewModel.phase == .hitStop {
                CharacterSpriteRenderer.drawImpactBurst(
                    context: &context,
                    center: prizeCenter,
                    outerRadius: 74,
                    rays: 8,
                    rotation: 0.22,
                    fill: ArcadeTheme.gold,
                    alpha: 0.96
                )
                context.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .color(Color.white.opacity(0.16))
                )
            } else if viewModel.phase == .roundReveal {
                let burstProg = DeterministicMath.clamp(revealAge / 0.45, min: 0.0, max: 1.0)
                if burstProg < 1.0 {
                    CharacterSpriteRenderer.drawImpactBurst(
                        context: &context,
                        center: prizeCenter,
                        outerRadius: 48 + CGFloat(burstProg) * 44,
                        rays: 8,
                        rotation: 0.22 + burstProg * 0.5,
                        fill: ArcadeTheme.gold,
                        alpha: (1.0 - burstProg) * 0.85
                    )
                }
                let confettiProg = DeterministicMath.clamp(revealAge / 1.25, min: 0.0, max: 1.0)
                CharacterSpriteRenderer.drawConfettiBurst(
                    context: &context,
                    origin: prizeCenter,
                    progress: confettiProg,
                    spreadRadius: min(w, h) * 0.40,
                    count: 16,
                    seed: viewModel.roundIndex &+ 17
                )
            }
        }
    }

    private func drawMountainBand(
        context: inout GraphicsContext,
        width: CGFloat,
        baseY: CGFloat,
        peaks: [(CGFloat, CGFloat)],
        color: Color,
        offsetX: CGFloat
    ) {
        var path = Path()
        path.move(to: CGPoint(x: -12, y: baseY + 2))
        for (nx, ny) in peaks {
            path.addLine(to: CGPoint(x: nx * (width + 24) - 12 + offsetX, y: baseY * ny))
        }
        path.addLine(to: CGPoint(x: width + 12, y: baseY + 2))
        path.closeSubpath()
        context.fill(path, with: .color(color))
    }

    private func drawPaperLanterns(
        context: inout GraphicsContext,
        width: CGFloat,
        height: CGFloat,
        nowSec: Double,
        isCueGold: Bool
    ) {
        var cord = Path()
        let start = CGPoint(x: -4, y: height * 0.06)
        let end = CGPoint(x: width + 4, y: height * 0.06)
        let control = CGPoint(x: width * 0.50, y: height * 0.19)
        cord.move(to: start)
        cord.addQuadCurve(to: end, control: control)
        context.stroke(cord, with: .color(Color.white.opacity(0.18)), lineWidth: 1.2)

        let anchors: [CGFloat] = [0.11, 0.26, 0.74, 0.89]
        for (idx, u) in anchors.enumerated() {
            let oneMinus = 1.0 - u
            let ax = oneMinus * oneMinus * start.x + 2 * oneMinus * u * control.x + u * u * end.x
            let ay = oneMinus * oneMinus * start.y + 2 * oneMinus * u * control.y + u * u * end.y
            let sway = isMotionPaused ? 0.0 : sin(nowSec * 1.55 + Double(idx) * 1.15) * 0.09
            let lanternW: CGFloat = 14
            let lanternH: CGFloat = 18

            var lCtx = context
            lCtx.translateBy(x: ax, y: ay)
            lCtx.rotate(by: .radians(sway))

            let bodyCenter = CGPoint(x: 0, y: 12)
            let glowR: CGFloat = isCueGold ? 28 : 22
            lCtx.fill(
                Path(ellipseIn: CGRect(x: bodyCenter.x - glowR, y: bodyCenter.y - glowR, width: glowR * 2, height: glowR * 2)),
                with: .radialGradient(
                    Gradient(colors: [Color(hex: isCueGold ? 0xFFE066 : 0xFB923C, alpha: isCueGold ? 0.34 : 0.24), .clear]),
                    center: bodyCenter,
                    startRadius: 2,
                    endRadius: glowR
                )
            )

            var stem = Path()
            stem.move(to: .zero)
            stem.addLine(to: CGPoint(x: 0, y: 4))
            lCtx.stroke(stem, with: .color(Color.white.opacity(0.35)), lineWidth: 1)

            let bodyRect = CGRect(x: -lanternW * 0.5, y: 4, width: lanternW, height: lanternH)
            lCtx.fill(
                Path(ellipseIn: bodyRect),
                with: .radialGradient(
                    Gradient(colors: [Color(hex: 0xFEF08A), Color(hex: 0xF97316), Color(hex: 0x9A3412)]),
                    center: CGPoint(x: -2, y: 11),
                    startRadius: 1,
                    endRadius: lanternH * 0.72
                )
            )
            lCtx.fill(Path(CGRect(x: -4, y: 3, width: 8, height: 2.5)), with: .color(Color(hex: 0x261433)))
            lCtx.fill(Path(CGRect(x: -3.5, y: 21, width: 7, height: 2.2)), with: .color(Color(hex: 0x261433)))
        }
    }

    private func drawPedestal(
        context: inout GraphicsContext,
        centerX: CGFloat,
        topY: CGFloat,
        width: CGFloat,
        height: CGFloat,
        isCueGold: Bool
    ) {
        let shadowRect = CGRect(x: centerX - width * 0.62, y: topY + height - 7, width: width * 1.24, height: 12)
        context.fill(Path(ellipseIn: shadowRect), with: .color(Color.black.opacity(0.50)))

        let bodyRect = CGRect(x: centerX - width * 0.44, y: topY + 6, width: width * 0.88, height: height - 6)
        context.fill(
            Path(roundedRect: bodyRect, cornerRadius: 6),
            with: .linearGradient(
                Gradient(colors: [Color(hex: 0x3A274E), Color(hex: 0x1F142C)]),
                startPoint: CGPoint(x: bodyRect.minX, y: bodyRect.minY),
                endPoint: CGPoint(x: bodyRect.maxX, y: bodyRect.maxY)
            )
        )
        context.stroke(
            Path(roundedRect: bodyRect, cornerRadius: 6),
            with: .color((isCueGold ? ArcadeTheme.gold : Color(hex: 0xC4B5FD)).opacity(0.38)),
            lineWidth: 1.1
        )

        // Beveled timber ledge & velvet top cushion
        let capRect = CGRect(x: centerX - width * 0.52, y: topY, width: width * 1.04, height: 10)
        context.fill(Path(roundedRect: capRect, cornerRadius: 5), with: .color(Color(hex: 0x4A3163)))
        context.stroke(Path(roundedRect: capRect, cornerRadius: 5), with: .color(ArcadeTheme.gold.opacity(isCueGold ? 0.80 : 0.34)), lineWidth: 1)

        let cushionRect = CGRect(x: centerX - width * 0.36, y: topY - 4, width: width * 0.72, height: 7)
        context.fill(Path(roundedRect: cushionRect, cornerRadius: 3.5), with: .color(Color(hex: 0x881337)))
    }

    private func drawGlassCloche(
        context: inout GraphicsContext,
        centerX: CGFloat,
        baseY: CGFloat,
        width: CGFloat,
        height: CGFloat,
        alpha: Double
    ) {
        let halfW = width * 0.5
        let archR = halfW
        let archCenterY = baseY - (height - archR)
        var dome = Path()
        dome.move(to: CGPoint(x: centerX - halfW, y: baseY))
        dome.addLine(to: CGPoint(x: centerX - halfW, y: archCenterY))
        dome.addArc(
            center: CGPoint(x: centerX, y: archCenterY),
            radius: archR,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: false
        )
        dome.addLine(to: CGPoint(x: centerX + halfW, y: baseY))
        dome.closeSubpath()

        context.fill(
            dome,
            with: .linearGradient(
                Gradient(colors: [
                    Color(hex: 0xEDE9FE).opacity(0.24 * alpha),
                    Color(hex: 0x94A3B8).opacity(0.11 * alpha),
                    Color(hex: 0xC4B5FD).opacity(0.18 * alpha)
                ]),
                startPoint: CGPoint(x: centerX - halfW, y: baseY - height),
                endPoint: CGPoint(x: centerX + halfW, y: baseY)
            )
        )
        context.stroke(dome, with: .color(Color(hex: 0xF5F3FF).opacity(0.54 * alpha)), lineWidth: 1.4)

        // Curved glass rim highlight
        var shine = Path()
        shine.move(to: CGPoint(x: centerX - halfW * 0.68, y: baseY - 10))
        shine.addQuadCurve(
            to: CGPoint(x: centerX - halfW * 0.24, y: baseY - height + 9),
            control: CGPoint(x: centerX - halfW * 0.76, y: baseY - height * 0.72)
        )
        context.stroke(shine, with: .color(Color.white.opacity(0.42 * alpha)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))

        // Finial knob
        let knobRect = CGRect(x: centerX - 4.5, y: baseY - height - 7, width: 9, height: 8)
        context.fill(Path(ellipseIn: knobRect), with: .color(Color(hex: 0xC4B5FD).opacity(0.75 * alpha)))
    }

    private func drawGoldenCrownBell(
        context: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        sway: Double
    ) {
        var bCtx = context
        bCtx.translateBy(x: center.x, y: center.y)
        bCtx.rotate(by: .radians(sway))

        // Brass clapper
        bCtx.fill(
            Path(ellipseIn: CGRect(x: -5.5, y: radius * 0.56, width: 11, height: 10)),
            with: .color(Color(hex: 0xB45309))
        )

        // Sculpted flared bell silhouette
        var bell = Path()
        bell.move(to: CGPoint(x: -radius * 0.96, y: radius * 0.68))
        bell.addQuadCurve(to: CGPoint(x: -radius * 0.68, y: -radius * 0.18), control: CGPoint(x: -radius * 0.72, y: radius * 0.36))
        bell.addArc(center: CGPoint(x: 0, y: -radius * 0.18), radius: radius * 0.68, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        bell.addQuadCurve(to: CGPoint(x: radius * 0.96, y: radius * 0.68), control: CGPoint(x: radius * 0.72, y: radius * 0.36))
        bell.closeSubpath()

        bCtx.fill(
            bell,
            with: .linearGradient(
                Gradient(colors: [Color(hex: 0xFFF4B8), Color(hex: 0xFFBE2E), Color(hex: 0xC27803)]),
                startPoint: CGPoint(x: -radius * 0.55, y: -radius),
                endPoint: CGPoint(x: radius * 0.75, y: radius * 0.8)
            )
        )
        bCtx.stroke(bell, with: .color(Color(hex: 0x422006)), lineWidth: 1.8)

        // Crown handle loop on top
        let handleRect = CGRect(x: -6, y: -radius * 1.12, width: 12, height: 10)
        bCtx.stroke(Path(ellipseIn: handleRect), with: .color(Color(hex: 0xFDE047)), lineWidth: 2.6)

        // Gleaming embedded 5-point cartoon star
        CharacterSpriteRenderer.drawCartoonStar(
            context: &bCtx,
            center: CGPoint(x: 0, y: radius * 0.12),
            outerRadius: radius * 0.42,
            rotation: 0,
            fill: Color(hex: 0xFFFBEB),
            stroke: Color(hex: 0x78350F)
        )
    }

    private func drawDecoyFeint(
        context: inout GraphicsContext,
        kind: SnatchDecoyKind,
        center: CGPoint,
        scale: CGFloat,
        alpha: Double
    ) {
        var dCtx = context
        dCtx.opacity = alpha
        dCtx.translateBy(x: center.x, y: center.y)
        dCtx.scaleBy(x: scale, y: scale)

        // Cold desaturated slate-indigo dashed halo with crisp cross marks (clearly NOT the gold cue)
        let haloRect = CGRect(x: -30, y: -30, width: 60, height: 60)
        dCtx.fill(Path(ellipseIn: haloRect), with: .color(Color(hex: 0x1E2438).opacity(0.68)))
        dCtx.stroke(
            Path(ellipseIn: haloRect),
            with: .color(Color(hex: 0x94A3B8).opacity(0.82)),
            style: StrokeStyle(lineWidth: 1.8, dash: [5, 4])
        )
        var cross = Path()
        cross.move(to: CGPoint(x: -18, y: -18))
        cross.addLine(to: CGPoint(x: 18, y: 18))
        cross.move(to: CGPoint(x: 18, y: -18))
        cross.addLine(to: CGPoint(x: -18, y: 18))
        dCtx.stroke(cross, with: .color(Color(hex: 0x64748B).opacity(0.42)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))

        let ink = Color(hex: 0x0F172A)
        switch kind {
        case .cactus:
            let pot = Path(roundedRect: CGRect(x: -12, y: 6, width: 24, height: 13), cornerRadius: 3)
            dCtx.fill(pot, with: .color(Color(hex: 0x6D546B)))
            dCtx.stroke(pot, with: .color(ink), lineWidth: 1.5)
            let trunk = Path(roundedRect: CGRect(x: -7, y: -17, width: 14, height: 25), cornerRadius: 7)
            let leftArm = Path(roundedRect: CGRect(x: -16, y: -8, width: 10, height: 7), cornerRadius: 3.5)
            let rightArm = Path(roundedRect: CGRect(x: 6, y: -11, width: 10, height: 7), cornerRadius: 3.5)
            for part in [leftArm, rightArm, trunk] {
                dCtx.fill(part, with: .color(Color(hex: 0x5B7B8C)))
                dCtx.stroke(part, with: .color(ink), lineWidth: 1.4)
            }
        case .boot:
            var boot = Path()
            boot.move(to: CGPoint(x: -9, y: -17))
            boot.addLine(to: CGPoint(x: 5, y: -17))
            boot.addLine(to: CGPoint(x: 5, y: 2))
            boot.addQuadCurve(to: CGPoint(x: 17, y: 11), control: CGPoint(x: 16, y: 2))
            boot.addLine(to: CGPoint(x: 16, y: 16))
            boot.addLine(to: CGPoint(x: -10, y: 16))
            boot.closeSubpath()
            dCtx.fill(boot, with: .color(Color(hex: 0x646D8A)))
            dCtx.stroke(boot, with: .color(ink), lineWidth: 1.6)
            var sole = Path()
            sole.move(to: CGPoint(x: -11, y: 16))
            sole.addLine(to: CGPoint(x: 17, y: 18))
            dCtx.stroke(sole, with: .color(Color(hex: 0xCBD5E1)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
        case .tinCan:
            dCtx.rotate(by: .degrees(-8))
            let body = Path(roundedRect: CGRect(x: -12, y: -10, width: 24, height: 25), cornerRadius: 4)
            dCtx.fill(
                body,
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0x94A3B8), Color(hex: 0x475569)]),
                    startPoint: CGPoint(x: -12, y: 0),
                    endPoint: CGPoint(x: 12, y: 0)
                )
            )
            dCtx.stroke(body, with: .color(ink), lineWidth: 1.5)
            // Curled peel-back lid
            let lid = Path(ellipseIn: CGRect(x: -11, y: -18, width: 18, height: 9))
            dCtx.fill(lid, with: .color(Color(hex: 0xCBD5E1)))
            dCtx.stroke(lid, with: .color(ink), lineWidth: 1.3)
        }
    }

    private func drawClockworkBrassDome(
        context: inout GraphicsContext,
        pedestalCenterX: CGFloat,
        pedestalTopY: CGFloat,
        width: CGFloat,
        closeProgress: Double
    ) {
        let clamped = DeterministicMath.clamp(closeProgress, min: 0.0, max: 1.0)
        let domeHeight: CGFloat = 54
        let openOffsetY: CGFloat = 86
        let currentBaseY = pedestalTopY - openOffsetY * CGFloat(1.0 - clamped)
        let halfW = width * 0.5
        let archCenterY = currentBaseY - (domeHeight - halfW * 0.78)

        // Slender vertical guide rods suspending the mechanical dome from above
        for sign in [-1.0, 1.0] {
            var rod = Path()
            let rx = pedestalCenterX + CGFloat(sign) * (halfW * 0.56)
            rod.move(to: CGPoint(x: rx, y: 0))
            rod.addLine(to: CGPoint(x: rx, y: currentBaseY - domeHeight + 8))
            context.stroke(rod, with: .color(Color(hex: 0xD6B16A).opacity(0.45)), lineWidth: 2.0)
        }

        // Remaining time closing arc framed cleanly beneath the canopy
        let urgent = clamped > 0.65
        let arcR = halfW + 10
        var gauge = Path()
        gauge.addArc(
            center: CGPoint(x: pedestalCenterX, y: pedestalTopY - 22),
            radius: arcR,
            startAngle: .degrees(190),
            endAngle: .degrees(190 + (1.0 - clamped) * 160.0),
            clockwise: false
        )
        context.stroke(
            gauge,
            with: .color((urgent ? ArcadeTheme.coral : ArcadeTheme.gold).opacity(0.88)),
            style: StrokeStyle(lineWidth: 3.2, lineCap: .round)
        )

        var hood = Path()
        hood.move(to: CGPoint(x: pedestalCenterX - halfW, y: currentBaseY))
        hood.addLine(to: CGPoint(x: pedestalCenterX - halfW, y: archCenterY))
        hood.addQuadCurve(
            to: CGPoint(x: pedestalCenterX, y: currentBaseY - domeHeight),
            control: CGPoint(x: pedestalCenterX - halfW, y: currentBaseY - domeHeight)
        )
        hood.addQuadCurve(
            to: CGPoint(x: pedestalCenterX + halfW, y: archCenterY),
            control: CGPoint(x: pedestalCenterX + halfW, y: currentBaseY - domeHeight)
        )
        hood.addLine(to: CGPoint(x: pedestalCenterX + halfW, y: currentBaseY))
        hood.closeSubpath()

        context.fill(
            hood,
            with: .linearGradient(
                Gradient(colors: [Color(hex: 0xD9A959), Color(hex: 0x8F6224), Color(hex: 0x563812)]),
                startPoint: CGPoint(x: pedestalCenterX - halfW, y: currentBaseY - domeHeight),
                endPoint: CGPoint(x: pedestalCenterX + halfW, y: currentBaseY)
            )
        )
        context.stroke(hood, with: .color(Color(hex: 0xFEF3C7).opacity(0.65)), lineWidth: 1.5)

        // Brass rivet band along lower rim
        let rim = CGRect(x: pedestalCenterX - halfW - 2, y: currentBaseY - 7, width: width + 4, height: 7)
        context.fill(Path(roundedRect: rim, cornerRadius: 3), with: .color(Color(hex: 0xB47B2B)))
        for i in 0..<5 {
            let rx = pedestalCenterX - halfW + 8 + CGFloat(i) * ((width - 16) / 4.0)
            context.fill(Path(ellipseIn: CGRect(x: rx - 1.5, y: currentBaseY - 5, width: 3, height: 3)), with: .color(Color(hex: 0xFEF3C7)))
        }
    }

    private func drawGlassShards(context: inout GraphicsContext, origin: CGPoint, progress: Double) {
        guard progress >= 0.0, progress < 1.0 else { return }
        let alpha = (1.0 - progress) * 0.82
        for i in 0..<10 {
            let angle = -.pi + (Double(i) / 9.0) * .pi
            let speed = 42.0 + Double((i &* 37) % 34)
            let dist = CGFloat(speed * (1.0 - pow(1.0 - progress, 2.2)))
            let px = origin.x + CGFloat(cos(angle)) * dist
            let py = origin.y + CGFloat(sin(angle)) * dist + CGFloat(progress * progress) * 30.0
            let spin = progress * (i % 2 == 0 ? 4.8 : -4.8)

            var sCtx = context
            sCtx.translateBy(x: px, y: py)
            sCtx.rotate(by: .radians(spin))
            var shard = Path()
            shard.move(to: CGPoint(x: 0, y: -5))
            shard.addLine(to: CGPoint(x: 3.5, y: 0))
            shard.addLine(to: CGPoint(x: 0, y: 5))
            shard.addLine(to: CGPoint(x: -3.5, y: 0))
            shard.closeSubpath()
            sCtx.fill(shard, with: .color(Color(hex: 0xF5F3FF).opacity(alpha)))
        }
    }
}

private struct SnatchHorizontalShake: GeometryEffect {
    var amount: CGFloat
    var shakes: Int
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let translation = amount * sin(animatableData * .pi * 2.0 * CGFloat(shakes))
        return ProjectionTransform(CGAffineTransform(translationX: translation, y: 0))
    }
}

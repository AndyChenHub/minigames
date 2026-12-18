import SwiftUI

/// Full-screen neon arcade console for COLOR DROP!.
/// Renders a falling chain of glossy 3D jewel balls descending toward a pulsing laser threshold,
/// paired with 0ms touch-down 4-color arcade keys and live multiplayer survival threat bars.
public struct ColorDropGameView: View {
    @ObservedObject public var viewModel: ColorDropViewModel
    public let onExit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var showExitConfirm = false
    @State private var keyResetToken: Int = 0

    private let accentRose = Color(hex: 0xFF5E7E)
    private let accentCyan = Color(hex: 0x06B6D4)

    public init(viewModel: ColorDropViewModel, onExit: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onExit = onExit
    }

    private var isMotionOff: Bool {
        ArcadeTheme.isUITestQuiesce || reduceMotion
    }

    public var body: some View {
        ZStack {
            // Deep obsidian-indigo neon arcade cabinet backdrop
            LinearGradient(
                colors: [
                    Color(hex: 0x0E1226),
                    Color(hex: 0x131832),
                    Color(hex: 0x090C18)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            if case .finished = viewModel.phase {
                ColorDropResultsView(
                    viewModel: viewModel,
                    onPlayAgain: {
                        guard viewModel.phase == .finished else { return }
                        if viewModel.mode == .solo {
                            viewModel.startSolo(config: viewModel.activeConfig)
                        } else if viewModel.isHost {
                            viewModel.startMultiplayerAsHost()
                        }
                    },
                    onExit: {
                        viewModel.leaveMatch()
                        onExit()
                    }
                )
                .transition(isMotionOff ? .identity : .opacity.combined(with: .scale(scale: 0.96)))
            } else {
                GeometryReader { viewport in
                    let isCompact = viewport.size.height < 690
                    VStack(spacing: isCompact ? 6 : 9) {
                        topHUDHeader

                        if viewModel.mode != .solo && viewModel.standings.count >= 2 {
                            liveRivalSurvivalStrip
                        }

                        chuteArena
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .frame(minHeight: isCompact ? 220 : 280)

                        colorButtonPad(isCompact: isCompact)
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, isCompact ? 4 : 8)
                    .padding(.bottom, isCompact ? 8 : 12)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            // Opening 3-2-1-GO countdown overlay
            if case .readyLeadIn = viewModel.phase, viewModel.disconnectBanner == nil {
                GameCountdownOverlay(
                    title: "COLOR DROP!",
                    subtitle: "Pop the bottom ball before it hits the laser",
                    accentColor: accentRose,
                    countdownNumber: viewModel.countdownNumber,
                    isLightBackdrop: false
                )
            } else if viewModel.showGoFlash && viewModel.disconnectBanner == nil {
                GameCountdownOverlay(
                    title: "COLOR DROP!",
                    subtitle: "GO!",
                    accentColor: ArcadeTheme.mint,
                    countdownNumber: 0,
                    isLightBackdrop: false
                )
            }

            if let msg = viewModel.disconnectBanner {
                disconnectOverlay(message: msg)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .defersSystemGestures(on: .bottom)
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                keyResetToken &+= 1
            }
            viewModel.handleScenePhase(newPhase)
        }
        .onChange(of: showExitConfirm) { _, showing in
            if showing {
                keyResetToken &+= 1
            }
            viewModel.setExitConfirmationPaused(showing)
        }
        .onChange(of: viewModel.phase) { _, _ in
            keyResetToken &+= 1
        }
        .onDisappear {
            keyResetToken &+= 1
        }
        .confirmationDialog("Leave Color Drop?", isPresented: $showExitConfirm, titleVisibility: .visible) {
            Button("Leave Game", role: .destructive) {
                viewModel.leaveMatch()
                onExit()
            }
            Button("Keep Playing", role: .cancel) {}
        }
    }

    // MARK: - Top HUD

    private var topHUDHeader: some View {
        HStack(spacing: 8) {
            Button {
                ArcadeFeedback.shared.playButtonTap()
                showExitConfirm = true
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.black.opacity(0.45), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Leave Color Drop")
            .accessibilityIdentifier("colorDrop.exitButton")
            .layoutPriority(2)

            Spacer(minLength: 4)

            // Center cleared count + streak + live speed multiplier
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "circle.hexagongrid.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(accentCyan)
                    Text(
                        viewModel.targetClears > 0
                            ? "\(viewModel.engine.clearedCount)/\(viewModel.targetClears)"
                            : "\(viewModel.engine.clearedCount)"
                    )
                    .font(.system(size: 18, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.stageWhite)
                }

                Rectangle()
                    .fill(Color.white.opacity(0.18))
                    .frame(width: 1, height: 15)

                Text(String(format: "%.1f×", viewModel.engine.speedMultiplier))
                    .font(.system(size: 12.5, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(viewModel.engine.speedMultiplier >= 2.0 ? ArcadeTheme.gold : accentCyan)

                if viewModel.engine.currentStreak >= 5 {
                    HStack(spacing: 2) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 11, weight: .black))
                        Text("\(viewModel.engine.currentStreak)")
                            .font(.system(size: 12, weight: .black))
                            .monospacedDigit()
                    }
                    .foregroundStyle(ArcadeTheme.gold)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.45), in: Capsule())
            .overlay(Capsule().strokeBorder(accentCyan.opacity(0.42), lineWidth: 1.2))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Cleared \(viewModel.engine.clearedCount) balls, speed \(String(format: "%.1f", viewModel.engine.speedMultiplier))x")
            .accessibilityIdentifier("colorDrop.scoreBadge")
            .layoutPriority(1)

            Spacer(minLength: 4)

            statusBadge
                .layoutPriority(2)
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        if let rem = viewModel.remainingSeconds {
            let secs = max(0, Int(ceil(rem)))
            let isUrgent = secs <= 5 && viewModel.phase == .playing
            HStack(spacing: 4) {
                Image(systemName: "timer")
                    .font(.system(size: 11, weight: .bold))
                Text("\(secs)s")
                    .font(.system(size: 14, weight: .black, design: .monospaced))
                    .monospacedDigit()
            }
            .foregroundStyle(isUrgent ? .white : ArcadeTheme.gold)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(isUrgent ? ArcadeTheme.coral : Color.black.opacity(0.45), in: Capsule())
            .overlay(Capsule().strokeBorder((isUrgent ? Color.white : ArcadeTheme.gold).opacity(0.55), lineWidth: 1.2))
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(secs) seconds remaining")
            .accessibilityIdentifier("colorDrop.statusBadge")
        } else if viewModel.engine.maxLives > 1 {
            let maxL = viewModel.engine.maxLives
            let remL = viewModel.engine.remainingLives
            let heartSize: CGFloat = maxL >= 5 ? 11.0 : 12.5
            HStack(spacing: maxL >= 5 ? 2 : 3) {
                ForEach(0..<maxL, id: \.self) { idx in
                    let alive = idx < remL
                    Image(systemName: alive ? "heart.fill" : "heart")
                        .font(.system(size: heartSize, weight: .black))
                        .foregroundStyle(alive ? accentRose : Color.white.opacity(0.28))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.45), in: Capsule())
            .overlay(Capsule().strokeBorder(accentRose.opacity(0.55), lineWidth: 1.2))
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(remL) of \(maxL) threshold saves remaining")
            .accessibilityIdentifier("colorDrop.statusBadge")
        } else {
            let danger = viewModel.engine.dangerPercent
            let isCritical = danger >= 75
            HStack(spacing: 4) {
                Image(systemName: isCritical ? "exclamationmark.triangle.fill" : "shield.fill")
                    .font(.system(size: 11, weight: .bold))
                Text("\(danger)%")
                    .font(.system(size: 13.5, weight: .black, design: .monospaced))
                    .monospacedDigit()
            }
            .foregroundStyle(isCritical ? .white : ArcadeTheme.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(isCritical ? ArcadeTheme.coral : Color.black.opacity(0.45), in: Capsule())
            .overlay(Capsule().strokeBorder((isCritical ? Color.white : accentRose).opacity(0.55), lineWidth: 1.2))
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Danger level \(danger) percent")
            .accessibilityIdentifier("colorDrop.statusBadge")
        }
    }

    // MARK: - Live Multiplayer Survival Strip

    private var liveRivalSurvivalStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(viewModel.standings) { player in
                    let isLocal = player.playerId == viewModel.localPlayerId
                    let dangerRatio = CGFloat(max(0, min(100, player.dangerPercent))) / 100.0
                    let barColor: Color = player.isEliminated
                        ? ArcadeTheme.coral
                        : (dangerRatio >= 0.75 ? ArcadeTheme.coral : (dangerRatio >= 0.52 ? ArcadeTheme.gold : ArcadeTheme.mint))

                    HStack(spacing: 7) {
                        Image(uiImage: CharacterPortraitCache.portrait(for: player.character))
                            .resizable()
                            .scaledToFit()
                            .frame(width: 24, height: 24)
                            .padding(1.5)
                            .background(player.character.primaryColor.opacity(0.24), in: Circle())
                            .overlay(Circle().strokeBorder(player.isEliminated ? ArcadeTheme.coral : player.character.primaryColor, lineWidth: 1.2))
                            .opacity(player.isEliminated ? 0.55 : 1.0)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 4) {
                                Text(isLocal ? "You" : safeName(player.displayName))
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundStyle(player.isEliminated ? ArcadeTheme.textTertiary : ArcadeTheme.stageWhite)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(player.isEliminated ? "OUT" : "\(player.cleared)")
                                    .font(.system(size: 11, weight: .black, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(player.isEliminated ? ArcadeTheme.coral : ArcadeTheme.gold)
                            }
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.14))
                                    Capsule()
                                        .fill(barColor)
                                        .frame(width: max(4, g.size.width * dangerRatio))
                                }
                            }
                            .frame(width: 68, height: 4.5)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        isLocal ? Color(hex: 0x1D2542) : Color.black.opacity(0.38),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                player.isEliminated
                                    ? ArcadeTheme.coral.opacity(0.45)
                                    : (isLocal ? accentCyan.opacity(0.58) : Color.white.opacity(0.14)),
                                lineWidth: 1.1
                            )
                    )
                }
            }
        }
        .frame(height: 44)
    }

    // MARK: - Falling Colored-Ball Chute Arena

    private var chuteArena: some View {
        let isTimelinePaused = isMotionOff || scenePhase != .active || viewModel.phase == .finished || viewModel.isSoloPaused
        return ZStack {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: isTimelinePaused)) { _ in
                let now = isMotionOff ? 0.0 : MonotonicClock.nowSeconds()
                Canvas { context, size in
                    drawChuteStage(context: &context, size: size, now: now)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(
                        viewModel.engine.dangerFraction >= 0.78
                            ? ArcadeTheme.coral.opacity(0.75)
                            : Color.white.opacity(0.18),
                        lineWidth: viewModel.engine.dangerFraction >= 0.78 ? 1.8 : 1.2
                    )
            )
            .shadow(color: Color.black.opacity(0.38), radius: 14, y: 6)

            // Spectator overlay if eliminated in a 3+ player match while rivals are still playing
            if viewModel.mode != .solo && viewModel.isLocalEliminated && viewModel.phase == .playing {
                VStack(spacing: 8) {
                    Image(systemName: "bolt.horizontal.circle.fill")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(ArcadeTheme.coral)
                    Text("Threshold Breached!")
                        .font(.system(size: 20, weight: .black))
                        .fontWidth(.condensed)
                        .foregroundStyle(ArcadeTheme.stageWhite)
                    Text("Cleared \(viewModel.engine.clearedCount) · watching remaining players…")
                        .font(.system(size: 12.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised.opacity(0.95), borderColor: ArcadeTheme.coral.opacity(0.55))
                .padding(.horizontal, 24)
            }
        }
        .modifier(ColorDropShakeEffect(animatableData: isMotionOff ? 0 : CGFloat(viewModel.shakeTrigger)))
        .animation(isMotionOff ? nil : .easeOut(duration: 0.24), value: viewModel.shakeTrigger)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(arenaAccessibilityLabel)
        .accessibilityIdentifier("colorDrop.arena")
    }

    private var arenaAccessibilityLabel: String {
        if let target = viewModel.engine.targetBall {
            return "Color Drop chute. Target ball is \(target.color.displayName). Danger \(viewModel.engine.dangerPercent) percent."
        }
        return "Color Drop chute."
    }

    private func drawChuteStage(context: inout GraphicsContext, size: CGSize, now: Double) {
        let w = size.width
        let h = size.height
        let centerX = w * 0.5
        let topY: CGFloat = 18.0
        let thresholdY: CGFloat = h - 26.0
        let chuteSpan = max(140.0, thresholdY - topY)
        let ballRadius = min(max(18.0, chuteSpan * CGFloat(ColorDropEngine.ballSpacing) * 0.44), min(32.0, w * 0.115))
        let chuteHalfW = ballRadius * 1.92
        let danger = viewModel.engine.dangerFraction

        // 1. Rich obsidian cabinet interior & radial core atmosphere
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(
                Gradient(colors: [Color(hex: 0x0C1022), Color(hex: 0x121833), Color(hex: 0x160E20)]),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: 0, y: h)
            )
        )

        let topGlow = GraphicsContext.Shading.radialGradient(
            Gradient(colors: [accentCyan.opacity(0.18), Color.clear]),
            center: CGPoint(x: centerX, y: topY + 20),
            startRadius: 8,
            endRadius: w * 0.56
        )
        context.fill(Path(CGRect(origin: .zero, size: size)), with: topGlow)

        // Dynamic crimson danger atmosphere near bottom threshold
        let dangerGlowOpacity = 0.14 + danger * 0.36
        let bottomGlow = GraphicsContext.Shading.radialGradient(
            Gradient(colors: [ArcadeTheme.coral.opacity(dangerGlowOpacity), Color.clear]),
            center: CGPoint(x: centerX, y: thresholdY + 6),
            startRadius: 6,
            endRadius: w * 0.62
        )
        context.fill(Path(CGRect(origin: .zero, size: size)), with: bottomGlow)

        // 2. Central obsidian chute glass lane + side guide rails + depth ticks
        let laneRect = CGRect(x: centerX - chuteHalfW, y: 0, width: chuteHalfW * 2, height: thresholdY)
        context.fill(Path(laneRect), with: .color(Color.black.opacity(0.36)))

        for sign in [-1.0, 1.0] {
            let rx = centerX + CGFloat(sign) * chuteHalfW
            var rail = Path()
            rail.move(to: CGPoint(x: rx, y: 0))
            rail.addLine(to: CGPoint(x: rx, y: thresholdY))
            context.stroke(
                rail,
                with: .linearGradient(
                    Gradient(colors: [accentCyan.opacity(0.45), Color.white.opacity(0.16), ArcadeTheme.coral.opacity(0.65)]),
                    startPoint: CGPoint(x: rx, y: 0),
                    endPoint: CGPoint(x: rx, y: thresholdY)
                ),
                lineWidth: 2.0
            )
        }

        // Subtle horizontal calibration ticks at 25%, 50%, 75%
        for frac in [0.25, 0.50, 0.75] {
            let ty = topY + chuteSpan * CGFloat(frac)
            for sign in [-1.0, 1.0] {
                let outerX = centerX + CGFloat(sign) * (chuteHalfW + 10)
                let innerX = centerX + CGFloat(sign) * (chuteHalfW + 3)
                var tick = Path()
                tick.move(to: CGPoint(x: innerX, y: ty))
                tick.addLine(to: CGPoint(x: outerX, y: ty))
                context.stroke(tick, with: .color(Color.white.opacity(frac >= 0.75 ? 0.34 : 0.16)), lineWidth: 1.5)
            }
        }

        // Wrong-tap downward red flash inside lane
        if !isMotionOff && viewModel.lastWrongAtMonotonic > 0 {
            let age = now - viewModel.lastWrongAtMonotonic
            if age >= 0 && age < 0.24 {
                let alpha = (1.0 - age / 0.24) * 0.28
                context.fill(Path(laneRect), with: .color(ArcadeTheme.coral.opacity(alpha)))
            }
        }

        // Shield-save electric cyan rebound wave
        if !isMotionOff && viewModel.lastShieldSaveAtMonotonic > 0 {
            let age = now - viewModel.lastShieldSaveAtMonotonic
            if age >= 0 && age < 0.42 {
                let p = age / 0.42
                let waveY = thresholdY - chuteSpan * CGFloat(0.65 * p)
                var wave = Path()
                wave.move(to: CGPoint(x: centerX - chuteHalfW, y: waveY))
                wave.addLine(to: CGPoint(x: centerX + chuteHalfW, y: waveY))
                context.stroke(wave, with: .color(accentCyan.opacity((1.0 - p) * 0.85)), lineWidth: CGFloat(6.0 * (1.0 - p) + 1.5))
            }
        }

        // 3. Laser Danger Threshold Bar at y = thresholdY
        let laserPulse = isMotionOff ? 0.8 : (0.72 + 0.28 * sin(now * (5.0 + danger * 9.0)))
        let dangerZoneRect = CGRect(x: 0, y: thresholdY, width: w, height: h - thresholdY)
        context.fill(
            Path(dangerZoneRect),
            with: .linearGradient(
                Gradient(colors: [ArcadeTheme.coral.opacity(0.32 * laserPulse), ArcadeTheme.coral.opacity(0.08)]),
                startPoint: CGPoint(x: 0, y: thresholdY),
                endPoint: CGPoint(x: 0, y: h)
            )
        )

        // Glowing laser beam + crisp core
        var laser = Path()
        laser.move(to: CGPoint(x: 12, y: thresholdY))
        laser.addLine(to: CGPoint(x: w - 12, y: thresholdY))
        context.stroke(laser, with: .color(ArcadeTheme.coral.opacity(0.45 * laserPulse)), lineWidth: 8.0)
        context.stroke(laser, with: .color(Color(hex: 0xFF6B7B).opacity(0.95)), lineWidth: 2.6)
        context.stroke(laser, with: .color(Color.white.opacity(0.75 * laserPulse)), lineWidth: 1.0)

        let dangerLabel = Text("DANGER THRESHOLD")
            .font(.system(size: 11, weight: .black))
            .tracking(1.6)
            .foregroundStyle(Color(hex: 0xFDA4AF).opacity(0.88))
        context.draw(dangerLabel, at: CGPoint(x: centerX, y: thresholdY + 13), anchor: .center)

        // 4. Chain energy spine connecting consecutive visible balls
        let balls = viewModel.engine.balls
        let headNormY = viewModel.engine.chainHeadY
        let headPtY = topY + chuteSpan * CGFloat(headNormY)

        if balls.count >= 2 {
            let tailNormY = headNormY - Double(min(balls.count - 1, 9)) * ColorDropEngine.ballSpacing
            let tailPtY = max(0, topY + chuteSpan * CGFloat(tailNormY))
            var spine = Path()
            spine.move(to: CGPoint(x: centerX, y: tailPtY))
            spine.addLine(to: CGPoint(x: centerX, y: headPtY))
            context.stroke(spine, with: .color(Color.white.opacity(0.18)), lineWidth: 5.0)
            context.stroke(spine, with: .color(accentCyan.opacity(0.35)), lineWidth: 2.0)
        }

        // 5. Draw chain balls from top to bottom so the bottom-most target ball (index 0) sits cleanly on top
        let maxVisible = min(balls.count, 10)
        for idx in stride(from: maxVisible - 1, through: 0, by: -1) {
            let ball = balls[idx]
            let normY = headNormY - Double(idx) * ColorDropEngine.ballSpacing
            let ptY = topY + chuteSpan * CGFloat(normY)
            guard ptY >= -ballRadius * 1.4 && ptY <= thresholdY + ballRadius else { continue }
            let isTarget = (idx == 0)
            let r = isTarget ? ballRadius * 1.08 : ballRadius * 0.94
            drawJewelBall(
                context: &context,
                center: CGPoint(x: centerX, y: ptY),
                radius: r,
                color: ball.color,
                isTarget: isTarget,
                danger: danger,
                now: now
            )
        }

        // 6. Top emitter nozzle housing so incoming balls emerge cleanly from a hardware chute
        let nozzleW = chuteHalfW * 2.16
        let nozzleRect = CGRect(x: centerX - nozzleW * 0.5, y: -4, width: nozzleW, height: 18)
        context.fill(
            Path(roundedRect: nozzleRect, cornerRadius: 8),
            with: .linearGradient(
                Gradient(colors: [Color(hex: 0x334155), Color(hex: 0x1E293B)]),
                startPoint: CGPoint(x: nozzleRect.midX, y: nozzleRect.minY),
                endPoint: CGPoint(x: nozzleRect.midX, y: nozzleRect.maxY)
            )
        )
        context.stroke(
            Path(roundedRect: nozzleRect, cornerRadius: 8),
            with: .color(accentCyan.opacity(0.55)),
            lineWidth: 1.2
        )

        // 7. Crystal shatter bursts on cleared balls
        if !isMotionOff {
            for burst in viewModel.bursts {
                let age = now - burst.createdAtSeconds
                guard age >= 0 && age < 0.36 else { continue }
                let p = age / 0.36
                let inv = 1.0 - p
                let eased = 1.0 - inv * inv
                let by = topY + chuteSpan * CGFloat(burst.normalizedY)
                let fillColor = Color(hex: burst.color.primaryHex)

                let ringR = ballRadius * CGFloat(0.9 + eased * 1.35)
                context.stroke(
                    Path(ellipseIn: CGRect(x: centerX - ringR, y: by - ringR, width: ringR * 2, height: ringR * 2)),
                    with: .color(fillColor.opacity(inv * 0.85)),
                    lineWidth: CGFloat(3.0 * inv + 0.8)
                )

                for i in 0..<8 {
                    let ang = Double(i) * (.pi / 4.0) + Double(burst.id % 5) * 0.22
                    let dist = ballRadius * CGFloat(0.45 + eased * 2.1)
                    let px = centerX + CGFloat(cos(ang)) * dist
                    let py = by + CGFloat(sin(ang)) * dist
                    let sr = max(2.2, ballRadius * 0.16 * CGFloat(inv))
                    context.fill(
                        Path(ellipseIn: CGRect(x: px - sr, y: py - sr, width: sr * 2, height: sr * 2)),
                        with: .color(Color(hex: burst.color.highlightHex).opacity(inv))
                    )
                }
            }

            // 8. Floating score / warning popups
            for popup in viewModel.popups {
                let age = now - popup.createdAtSeconds
                guard age >= 0 && age < 0.55 else { continue }
                let p = age / 0.55
                let inv = 1.0 - p
                let py = topY + chuteSpan * CGFloat(popup.normalizedY) - CGFloat(p * 34.0)
                let popupColor: Color = popup.isShieldSave
                    ? accentCyan
                    : (popup.isPositive ? ArcadeTheme.gold : ArcadeTheme.coral)
                let label = Text(popup.text)
                    .font(.system(size: 14, weight: .black))
                    .foregroundStyle(popupColor.opacity(inv))
                context.draw(label, at: CGPoint(x: centerX + chuteHalfW + 34, y: py), anchor: .center)
            }
        }
    }

    private func drawJewelBall(
        context: inout GraphicsContext,
        center: CGPoint,
        radius r: CGFloat,
        color: ColorDropBallColor,
        isTarget: Bool,
        danger: Double,
        now: Double
    ) {
        let baseColor = Color(hex: color.primaryHex)
        let highlight = Color(hex: color.highlightHex)
        let deep = Color(hex: color.deepHex)

        // Subtle animated target reticle around the bottom-most active ball
        if isTarget {
            let pulse = isMotionOff ? 1.0 : (1.0 + 0.06 * sin(now * (6.0 + danger * 8.0)))
            let haloR = r * CGFloat(1.36 * pulse)
            let haloRect = CGRect(x: center.x - haloR, y: center.y - haloR, width: haloR * 2, height: haloR * 2)
            context.fill(
                Path(ellipseIn: haloRect),
                with: .radialGradient(
                    Gradient(colors: [baseColor.opacity(0.42), baseColor.opacity(0.08), Color.clear]),
                    center: center,
                    startRadius: r * 0.65,
                    endRadius: haloR
                )
            )

            // Crisp corner reticle ring + side chevrons
            let ringR = r * 1.18
            let ringRect = CGRect(x: center.x - ringR, y: center.y - ringR, width: ringR * 2, height: ringR * 2)
            context.stroke(
                Path(ellipseIn: ringRect),
                with: .color(Color.white.opacity(0.82)),
                style: StrokeStyle(lineWidth: 2.0, dash: [7, 5])
            )

            for sign in [-1.0, 1.0] {
                let tipX = center.x + CGFloat(sign) * (r * 1.38)
                let baseX = center.x + CGFloat(sign) * (r * 1.72)
                var arrow = Path()
                arrow.move(to: CGPoint(x: tipX, y: center.y))
                arrow.addLine(to: CGPoint(x: baseX, y: center.y - 5.5))
                arrow.addLine(to: CGPoint(x: baseX, y: center.y + 5.5))
                arrow.closeSubpath()
                context.fill(arrow, with: .color(Color.white.opacity(0.92)))
            }
        }

        // Soft ambient drop shadow
        let shadowRect = CGRect(x: center.x - r, y: center.y - r + 4, width: r * 2, height: r * 2)
        context.fill(Path(ellipseIn: shadowRect), with: .color(Color.black.opacity(0.38)))

        // Glossy 3D radial sphere fill
        let ballRect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
        let sphereGrad = GraphicsContext.Shading.radialGradient(
            Gradient(colors: [highlight, baseColor, deep]),
            center: CGPoint(x: center.x - r * 0.30, y: center.y - r * 0.34),
            startRadius: r * 0.08,
            endRadius: r * 1.12
        )
        context.fill(Path(ellipseIn: ballRect), with: sphereGrad)

        // Crisp rim border
        context.stroke(
            Path(ellipseIn: ballRect),
            with: .color(Color.white.opacity(isTarget ? 0.90 : 0.42)),
            lineWidth: isTarget ? 2.2 : 1.2
        )

        // Upper-left glossy specular highlight
        let specW = r * 0.62
        let specH = r * 0.32
        let specRect = CGRect(x: center.x - r * 0.44, y: center.y - r * 0.66, width: specW, height: specH)
        context.fill(Path(ellipseIn: specRect), with: .color(Color.white.opacity(0.34)))

        // Colorblind-safe geometric emblem centered inside each orb
        drawOrbEmblem(context: &context, center: center, radius: r * 0.40, color: color)
    }

    private func drawOrbEmblem(
        context: inout GraphicsContext,
        center: CGPoint,
        radius s: CGFloat,
        color: ColorDropBallColor
    ) {
        let ink = Color.white.opacity(0.92)
        switch color {
        case .red:
            // Crisp diamond
            var p = Path()
            p.move(to: CGPoint(x: center.x, y: center.y - s))
            p.addLine(to: CGPoint(x: center.x + s * 0.85, y: center.y))
            p.addLine(to: CGPoint(x: center.x, y: center.y + s))
            p.addLine(to: CGPoint(x: center.x - s * 0.85, y: center.y))
            p.closeSubpath()
            context.fill(p, with: .color(ink))

        case .blue:
            // Crisp ring circle
            let rect = CGRect(x: center.x - s * 0.78, y: center.y - s * 0.78, width: s * 1.56, height: s * 1.56)
            context.stroke(Path(ellipseIn: rect), with: .color(ink), lineWidth: max(2.2, s * 0.34))

        case .green:
            // Crisp upward triangle
            var p = Path()
            p.move(to: CGPoint(x: center.x, y: center.y - s * 0.92))
            p.addLine(to: CGPoint(x: center.x + s * 0.94, y: center.y + s * 0.76))
            p.addLine(to: CGPoint(x: center.x - s * 0.94, y: center.y + s * 0.76))
            p.closeSubpath()
            context.fill(p, with: .color(ink))

        case .gold:
            // Crisp 4-point star
            var p = Path()
            let inner = s * 0.38
            for i in 0..<8 {
                let rad = (i % 2 == 0) ? s : inner
                let angle = Double(i) * (.pi / 4.0) - (.pi / 2.0)
                let pt = CGPoint(x: center.x + CGFloat(cos(angle)) * rad, y: center.y + CGFloat(sin(angle)) * rad)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.closeSubpath()
            context.fill(p, with: .color(Color(hex: 0x1E1202).opacity(0.84)))
        }
    }

    // MARK: - 0ms 4-Color Tactile Key Pad

    private func colorButtonPad(isCompact: Bool) -> some View {
        let keyHeight: CGFloat = isCompact ? 72 : 82
        let isEnabled = (viewModel.phase == .playing && !viewModel.isSoloPaused && !viewModel.isLocalEliminated)

        return HStack(spacing: 9) {
            ForEach(ColorDropBallColor.allCases) { ballColor in
                ColorDropTouchKey(
                    ballColor: ballColor,
                    height: keyHeight,
                    isEnabled: isEnabled,
                    resetToken: keyResetToken,
                    onTouchDown: {
                        viewModel.handleColorTap(ballColor)
                    }
                )
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("colorDrop.colorPad")
    }

    // MARK: - Helpers

    private func safeName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Player" : trimmed
    }

    private func disconnectOverlay(message: String) -> some View {
        ZStack {
            Color.black.opacity(0.74).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(ArcadeTheme.coral)
                Text(message)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .multilineTextAlignment(.center)
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    viewModel.leaveMatch()
                    onExit()
                } label: {
                    Text("Back to Home")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(ArcadeTheme.stageInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                }
                .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 13))
            }
            .padding(22)
            .frame(maxWidth: 300)
            .consolePanel(cornerRadius: 22, fill: ArcadeTheme.surfaceRaised)
            .padding(.horizontal, 24)
        }
    }
}

/// Zero-latency touch-down glossy arcade key with `@GestureState` cancellation safety.
private struct ColorDropTouchKey: View {
    let ballColor: ColorDropBallColor
    let height: CGFloat
    let isEnabled: Bool
    let resetToken: Int
    let onTouchDown: () -> Void

    @GestureState private var isGestureActive = false
    @State private var isPressed = false

    var body: some View {
        let fill = Color(hex: ballColor.primaryHex)
        let deep = Color(hex: ballColor.deepHex)
        let ink = ArcadeTheme.inkColor(onHex: ballColor.primaryHex)

        VStack(spacing: 5) {
            Image(systemName: ballColor.symbolName)
                .font(.system(size: 22, weight: .black))
                .foregroundStyle(ink)
            Text(ballColor.displayName.uppercased())
                .font(.system(size: 11, weight: .black))
                .tracking(0.5)
                .foregroundStyle(ink.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [fill.opacity(isPressed ? 0.85 : 1.0), deep],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(isPressed ? 0.85 : 0.36), lineWidth: isPressed ? 2.0 : 1.2)
        )
        .shadow(
            color: fill.opacity(isPressed ? 0.16 : 0.32),
            radius: isPressed ? 4 : 10,
            y: isPressed ? 2 : 5
        )
        .scaleEffect(isPressed ? 0.94 : 1.0)
        .opacity(isEnabled ? 1.0 : 0.58)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($isGestureActive) { _, state, _ in
                    state = true
                }
                .onChanged { _ in
                    guard isEnabled, !isPressed else { return }
                    isPressed = true
                    onTouchDown()
                }
                .onEnded { _ in
                    isPressed = false
                }
        )
        .onChange(of: isGestureActive) { _, active in
            if !active && isPressed {
                isPressed = false
            }
        }
        .onChange(of: resetToken) { _, _ in
            isPressed = false
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Match \(ballColor.displayName)")
        .accessibilityAction {
            guard isEnabled else { return }
            onTouchDown()
        }
        .accessibilityIdentifier("colorDrop.colorButton.\(ballColor.rawValue)")
    }
}

private struct ColorDropShakeEffect: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let translation = sin(animatableData * .pi * 4.0) * 6.5
        return ProjectionTransform(CGAffineTransform(translationX: translation, y: 0))
    }
}

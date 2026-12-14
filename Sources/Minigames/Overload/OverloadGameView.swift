import SwiftUI

/// Full-screen gameplay console for OVERLOAD! supporting both the 6-module solo cockpit
/// and 2–8 player real-time asymmetric local Wi-Fi cooperative reactor stabilization.
public struct OverloadGameView: View {
    @ObservedObject var viewModel: OverloadViewModel
    public let onExit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var showExitConfirm = false
    @State private var didExplicitlyExit = false
    @State private var shieldPulse = false

    public init(viewModel: OverloadViewModel, onExit: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onExit = onExit
    }

    private var isMotionPaused: Bool {
        ArcadeTheme.isUITestQuiesce || reduceMotion
    }

    public var body: some View {
        ZStack {
            backdropLayer

            if viewModel.phase == .finished, let summary = viewModel.finalSummary {
                OverloadResultsView(
                    viewModel: viewModel,
                    summary: summary,
                    onPlayAgain: { nextConfig in
                        viewModel.restartFromResults(with: nextConfig)
                    },
                    onExit: {
                        performExplicitExit()
                    }
                )
            } else {
                activeConsoleBody
            }

            if viewModel.phase == .readyLeadIn {
                GameCountdownOverlay(
                    title: "OVERLOAD!",
                    subtitle: viewModel.isSolo
                        ? "Match every directive before its fuse ends"
                        : "Call out directives for your crew to flip",
                    accentColor: Color(hex: 0xF43F5E),
                    countdownNumber: viewModel.countdownNumber,
                    isLightBackdrop: false
                )
            } else if viewModel.showGoFlash {
                GameCountdownOverlay(
                    title: "OVERLOAD!",
                    subtitle: "Core online",
                    accentColor: ArcadeTheme.mint,
                    countdownNumber: 0,
                    isLightBackdrop: false
                )
            }

            if viewModel.phase == .paused && !showExitConfirm {
                pausedOverlay
            }

            if let message = viewModel.disconnectBanner {
                disconnectOverlay(message: message)
            }
        }
        .preferredColorScheme(.dark)
        .defersSystemGestures(on: .bottom)
        .onChange(of: scenePhase) { _, newPhase in
            viewModel.handleScenePhase(newPhase)
        }
        .onChange(of: showExitConfirm) { _, isPresented in
            if !isPresented && !didExplicitlyExit {
                viewModel.setExitPromptPresented(false)
            }
        }
        .onChange(of: viewModel.shieldDamageTrigger) { _, _ in
            guard !isMotionPaused else { return }
            shieldPulse = true
            Task {
                try? await Task.sleep(nanoseconds: 280_000_000)
                await MainActor.run {
                    shieldPulse = false
                }
            }
        }
        .onDisappear {
            shieldPulse = false
        }
        .confirmationDialog(
            "Leave this shift?",
            isPresented: $showExitConfirm,
            titleVisibility: .visible
        ) {
            Button("Leave Game", role: .destructive) {
                performExplicitExit()
            }
            Button("Keep Playing", role: .cancel) {
                viewModel.setExitPromptPresented(false)
            }
        } message: {
            Text(viewModel.isHost
                 ? "Returning to the lobby ends this co-op shift for everyone connected."
                 : "Progress from the current shift will not be saved.")
        }
    }

    private func performExplicitExit() {
        guard !didExplicitlyExit else { return }
        didExplicitlyExit = true
        showExitConfirm = false
        viewModel.leaveMatch()
        onExit()
    }

    // MARK: - Backdrop

    private var backdropLayer: some View {
        let baseHeat = viewModel.snapshot?.heat ?? 0.16
        let topGlowHex: UInt32 = baseHeat >= 0.72 ? 0x5C1222 : (baseHeat >= 0.42 ? 0x4A2210 : 0x102736)

        return ZStack {
            LinearGradient(
                colors: [Color(hex: 0x140E12), ArcadeTheme.void],
                startPoint: .top,
                endPoint: .bottom
            )

            RadialGradient(
                colors: [
                    Color(hex: topGlowHex, alpha: 0.62),
                    Color(hex: 0x1A0F14, alpha: 0.22),
                    Color.clear
                ],
                center: UnitPoint(x: 0.5, y: 0.08),
                startRadius: 14,
                endRadius: 360
            )
            .animation(isMotionPaused ? nil : .easeOut(duration: 0.35), value: topGlowHex)

            StageFilmGrainOverlay(opacity: 0.036)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    // MARK: - Active Console Layout

    private var activeConsoleBody: some View {
        GeometryReader { geo in
            let safeHeight = max(560, geo.size.height)
            let isCompact = safeHeight < 690
            let controlIds = viewModel.localControlIds
            let isSixModuleDeck = controlIds.count > 4

            VStack(spacing: isCompact ? 8 : 12) {
                topHUDBar

                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: ArcadeTheme.isUITestQuiesce || viewModel.phase != .playing)) { _ in
                    let nowLocalMs = MonotonicClock.nowMs()
                    let nowSeconds = MonotonicClock.nowSeconds()

                    VStack(spacing: isCompact ? 8 : 11) {
                        reactorCoreStage(
                            nowLocalMs: nowLocalMs,
                            nowSeconds: nowSeconds,
                            isCompact: isCompact
                        )
                        .frame(height: isCompact ? 98 : 124)

                        directiveArea(
                            nowLocalMs: nowLocalMs,
                            nowSeconds: nowSeconds,
                            isCompact: isCompact
                        )
                        .frame(height: isCompact ? 84 : 96)
                    }
                }

                controlDeck(
                    controlIds: controlIds,
                    isSixModuleDeck: isSixModuleDeck,
                    isCompact: isCompact
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 16)
            .padding(.top, isCompact ? 6 : 10)
            .padding(.bottom, isCompact ? 10 : 16)
            .frame(maxWidth: 540, maxHeight: .infinity, alignment: .top)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .modifier(OverloadShakeEffect(animatableData: CGFloat(isMotionPaused ? 0 : viewModel.shakeTrigger)))
            .animation(isMotionPaused ? nil : .easeOut(duration: 0.30), value: viewModel.shakeTrigger)
        }
    }

    // MARK: - Top HUD

    private var topHUDBar: some View {
        let shields = viewModel.snapshot?.shields ?? OverloadRules.maxShields
        let maxShields = viewModel.snapshot?.maxShields ?? OverloadRules.maxShields
        let score = viewModel.snapshot?.teamScore ?? 0

        return HStack(spacing: 10) {
            Button {
                ArcadeFeedback.shared.playButtonTap()
                viewModel.setExitPromptPresented(true)
                showExitConfirm = true
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.09), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.20), lineWidth: 1))
            }
            .buttonStyle(CartridgePressStyle(depth: 1))
            .accessibilityLabel("Leave shift")
            .accessibilityIdentifier("overload.exitButton")

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                if let rem = viewModel.remainingSeconds {
                    let secs = max(0, Int(ceil(rem)))
                    HStack(spacing: 3) {
                        Image(systemName: "timer")
                            .font(.system(size: 11.5, weight: .bold))
                        Text("\(secs)s")
                            .font(.system(size: 13.5, weight: .black, design: .monospaced))
                            .monospacedDigit()
                    }
                    .foregroundStyle(secs <= 10 ? ArcadeTheme.coral : ArcadeTheme.gold)
                    .padding(.trailing, 4)
                }
                ForEach(0..<maxShields, id: \.self) { index in
                    let intact = index < shields
                    Image(systemName: intact ? "shield.fill" : "shield")
                        .font(.system(size: maxShields >= 5 ? 12 : 14, weight: .bold))
                        .foregroundStyle(intact ? Color(hex: 0xF43F5E) : Color.white.opacity(0.24))
                }
            }
            .padding(.horizontal, 13)
            .frame(height: 36)
            .background(
                (shieldPulse ? Color(hex: 0xF43F5E, alpha: 0.28) : Color.white.opacity(0.08)),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    shieldPulse ? Color(hex: 0xF43F5E, alpha: 0.78) : Color.white.opacity(0.16),
                    lineWidth: 1
                )
            )
            .scaleEffect(shieldPulse ? 1.07 : 1.0)
            .animation(isMotionPaused ? nil : .easeOut(duration: 0.18), value: shieldPulse)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(shields) of \(maxShields) hull shields")
            .accessibilityIdentifier("overload.shieldsBadge")

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                Text("\(score)")
                    .font(.system(size: 17, weight: .black))
                    .fontWidth(.condensed)
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text("PTS")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ArcadeTheme.sand)
            }
            .padding(.horizontal, 12)
            .frame(minWidth: 70, minHeight: 36)
            .background(Color.white.opacity(0.08), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(score) points")
            .accessibilityIdentifier("overload.scoreBadge")
        }
        .frame(height: 44)
    }

    // MARK: - Live Shared Reactor Core

    private func reactorCoreStage(
        nowLocalMs: Int64,
        nowSeconds: Double,
        isCompact: Bool
    ) -> some View {
        let snap = viewModel.snapshot
        let sector = snap?.sector ?? 1
        let progress = snap?.sectorProgress ?? 0
        let goal = max(1, snap?.sectorGoal ?? 6)
        let ratio = DeterministicMath.clamp(Double(progress) / Double(goal), min: 0.0, max: 1.0)
        let combo = snap?.teamCombo ?? 0
        let heat = viewModel.effectiveHeat(atLocalMs: nowLocalMs)
        let ringColor = coreHeatColor(for: heat)
        let targetSectors = viewModel.config.targetSectors
        let sectorHeading = targetSectors > 0 ? "Sector \(sector) of \(targetSectors)" : "Sector \(sector)"
        let orbSize: CGFloat = isCompact ? 76 : 96
        let animTime = isMotionPaused ? 0.0 : nowSeconds

        return HStack(spacing: isCompact ? 13 : 16) {
            ZStack {
                OverloadReactorOrbCanvas(
                    heat: heat,
                    sectorProgress: ratio,
                    timeSeconds: animTime,
                    burst: isMotionPaused ? nil : viewModel.activeBurst
                )
                .frame(width: orbSize, height: orbSize)

                Text("S\(sector)")
                    .font(.system(size: isCompact ? 18 : 22, weight: .black))
                    .fontWidth(.condensed)
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .shadow(color: Color.black.opacity(0.75), radius: 5, y: 1)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: isCompact ? 6 : 8) {
                HStack(alignment: .center, spacing: 6) {
                    Text(sectorHeading)
                        .font(.system(size: isCompact ? 19 : 22, weight: .black))
                        .fontWidth(.condensed)
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.stageWhite)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Spacer(minLength: 4)

                    if combo >= 2 {
                        HStack(spacing: 3) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text("x\(combo)")
                                .font(.system(size: 11.5, weight: .black))
                                .monospacedDigit()
                        }
                        .foregroundStyle(ArcadeTheme.inkOnGold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(ArcadeTheme.gold, in: Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                    } else if !viewModel.isSolo {
                        HStack(spacing: 4) {
                            Image(systemName: "person.2.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text("\(viewModel.crewCount)")
                                .font(.system(size: 11.5, weight: .bold))
                                .monospacedDigit()
                        }
                        .foregroundStyle(ArcadeTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.09), in: Capsule())
                    } else if viewModel.config.difficulty >= 2 {
                        Text("Hard")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color(hex: 0xFDA4AF))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color(hex: 0xF43F5E, alpha: 0.18), in: Capsule())
                    }
                }

                HStack(spacing: 8) {
                    GeometryReader { barGeo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(0.10))
                            Capsule()
                                .fill(ringColor)
                                .frame(width: max(ratio > 0 ? 8 : 0, barGeo.size.width * CGFloat(ratio)))
                                .animation(isMotionPaused ? nil : .easeOut(duration: 0.20), value: ratio)
                        }
                    }
                    .frame(height: 6)

                    Text("\(progress)/\(goal)")
                        .font(.system(size: 11.5, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.textSecondary)
                        .fixedSize(horizontal: true, vertical: false)
                }

                coreEventFeedRow(burst: viewModel.activeBurst, nowSeconds: nowSeconds)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, isCompact ? 10 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(hex: 0x131217))
                .shadow(color: Color.black.opacity(0.38), radius: 14, y: 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    heat >= 0.72 ? Color(hex: 0xF43F5E, alpha: 0.48) : Color.white.opacity(0.14),
                    lineWidth: 1
                )
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(sectorHeading), \(progress) of \(goal) fixes completed\(combo >= 2 ? ", \(combo) times combo" : "")")
        .accessibilityIdentifier("overload.coreStage")
    }

    @ViewBuilder
    private func coreEventFeedRow(burst: OverloadCoreBurst?, nowSeconds: Double) -> some View {
        let isFresh = burst.map { (nowSeconds - $0.createdAtSeconds) < 3.4 || isMotionPaused } ?? false
        if let burst, isFresh {
            let tint = Color(hex: burst.accentHex)
            HStack(spacing: 6) {
                if let character = burst.character, !viewModel.isSolo {
                    Image(uiImage: CharacterPortraitCache.portrait(for: character))
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 19, height: 19)
                        .background(character.primaryColor.opacity(0.28), in: Circle())
                        .overlay(Circle().strokeBorder(character.primaryColor, lineWidth: 1.1))
                } else {
                    Image(systemName: eventSymbol(for: burst.kind))
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(tint)
                }
                Text(burst.label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(burst.kind == .expired || burst.kind == .wrongTap ? Color(hex: 0xFDA4AF) : ArcadeTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
            }
        } else {
            Text(viewModel.isSolo ? "Hold the core steady" : "Call orders across your crew")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(ArcadeTheme.dusk)
                .lineLimit(1)
        }
    }

    private func eventSymbol(for kind: OverloadEventKind) -> String {
        switch kind {
        case .fixed: return "checkmark.circle.fill"
        case .sectorCleared: return "shield.checkered"
        case .wrongTap: return "exclamationmark.triangle.fill"
        case .expired: return "bolt.slash.fill"
        case .reassigned: return "arrow.triangle.2.circlepath"
        }
    }

    private func coreHeatColor(for heat: Double) -> Color {
        if heat >= 0.75 {
            return Color(hex: 0xF43F5E)
        }
        if heat >= 0.45 {
            return Color(hex: 0xF59E0B)
        }
        return Color(hex: 0x38BDF8)
    }

    // MARK: - Active Directive Fuse Banners

    private func directiveArea(
        nowLocalMs: Int64,
        nowSeconds: Double,
        isCompact: Bool
    ) -> some View {
        let directives = viewModel.localDirectives

        return Group {
            if directives.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "waveform")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ArcadeTheme.mint)
                    Text("Synchronizing directives")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(ArcadeTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ArcadeTheme.ink, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                )
            } else if directives.count == 1 {
                singleDirectiveBanner(
                    directives[0],
                    nowLocalMs: nowLocalMs,
                    nowSeconds: nowSeconds,
                    isCompact: isCompact
                )
            } else {
                HStack(spacing: 10) {
                    ForEach(Array(directives.prefix(2))) { directive in
                        compactDirectiveCard(
                            directive,
                            nowLocalMs: nowLocalMs,
                            nowSeconds: nowSeconds,
                            isCompact: isCompact
                        )
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overload.directiveArea")
    }

    private func singleDirectiveBanner(
        _ directive: OverloadDirective,
        nowLocalMs: Int64,
        nowSeconds: Double,
        isCompact: Bool
    ) -> some View {
        let spec = OverloadCatalog.module(for: directive.controlId)
        let accent = Color(hex: spec.accent.primaryHex)
        let fraction = viewModel.fuseFraction(for: directive, atLocalMs: nowLocalMs)
        let remainingSec = viewModel.remainingSeconds(for: directive, atLocalMs: nowLocalMs)
        let fuseColor = fuseBarColor(for: fraction)
        let isUrgent = fraction < 0.28
        let showOwnerHint = !viewModel.isSolo
            && viewModel.config.difficulty == 1
            && fraction < OverloadRules.normalHintThreshold
        let jitterX: CGFloat = (!isMotionPaused && viewModel.config.difficulty >= 2 && fraction < OverloadRules.hardJitterThreshold)
            ? CGFloat(sin(nowSeconds * 46.0 + Double(directive.id)) * 2.4)
            : 0.0

        return VStack(spacing: isCompact ? 8 : 10) {
            HStack(spacing: 12) {
                Image(systemName: spec.symbolName)
                    .font(.system(size: isCompact ? 18 : 20, weight: .bold))
                    .foregroundStyle(accent)
                    .frame(width: isCompact ? 40 : 44, height: isCompact ? 40 : 44)
                    .background(Color(hex: spec.accent.deepHex), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(accent.opacity(0.45), lineWidth: 1)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(spec.name)
                        .font(.system(size: isCompact ? 23 : 27, weight: .black))
                        .fontWidth(.condensed)
                        .foregroundStyle(ArcadeTheme.stageWhite)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)

                    HStack(spacing: 6) {
                        if showOwnerHint, let character = viewModel.ownerCharacter(for: directive) {
                            Circle()
                                .fill(character.primaryColor)
                                .frame(width: 7, height: 7)
                            Text(viewModel.ownerDisplayName(for: directive))
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(ArcadeTheme.stageWhite)
                                .lineLimit(1)
                        } else {
                            Text(spec.accent.subsystemLabel)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(accent.opacity(0.92))
                        }

                        Text(String(format: "%.1fs", remainingSec))
                            .font(.system(size: 11.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(isUrgent ? Color(hex: 0xFDA4AF) : ArcadeTheme.textSecondary)
                    }
                }

                Spacer(minLength: 6)

                Text(spec.targetBadgeText(for: directive.targetValue))
                    .font(.system(size: isCompact ? 15 : 16.5, weight: .black))
                    .fontWidth(.condensed)
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.inkColor(onHex: spec.accent.primaryHex))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(accent, in: Capsule())
                    .fixedSize(horizontal: true, vertical: false)
            }

            fuseBar(fraction: fraction, color: fuseColor, height: 5.5)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, isCompact ? 10 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(isUrgent ? Color(hex: 0x261117) : ArcadeTheme.surfaceRaised)
                .shadow(color: Color.black.opacity(0.36), radius: 12, y: 5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(isUrgent ? Color(hex: 0xF43F5E, alpha: 0.72) : accent.opacity(0.46), lineWidth: 1.2)
        )
        .offset(x: jitterX)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(spec.spokenInstruction(for: directive.targetValue)), \(Int(ceil(remainingSec))) seconds remaining")
    }

    private func compactDirectiveCard(
        _ directive: OverloadDirective,
        nowLocalMs: Int64,
        nowSeconds: Double,
        isCompact: Bool
    ) -> some View {
        let spec = OverloadCatalog.module(for: directive.controlId)
        let accent = Color(hex: spec.accent.primaryHex)
        let fraction = viewModel.fuseFraction(for: directive, atLocalMs: nowLocalMs)
        let remainingSec = viewModel.remainingSeconds(for: directive, atLocalMs: nowLocalMs)
        let fuseColor = fuseBarColor(for: fraction)
        let isUrgent = fraction < 0.28
        let jitterX: CGFloat = (!isMotionPaused && viewModel.config.difficulty >= 2 && fraction < OverloadRules.hardJitterThreshold)
            ? CGFloat(sin(nowSeconds * 46.0 + Double(directive.id)) * 2.0)
            : 0.0

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: spec.symbolName)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(accent)
                    .frame(width: 24, height: 24)
                    .background(Color(hex: spec.accent.deepHex), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                Text(spec.name)
                    .font(.system(size: isCompact ? 15.5 : 17, weight: .black))
                    .fontWidth(.condensed)
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)

                Spacer(minLength: 2)
            }

            HStack(alignment: .center, spacing: 6) {
                Text(spec.targetBadgeText(for: directive.targetValue))
                    .font(.system(size: 12.5, weight: .black))
                    .fontWidth(.condensed)
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.inkColor(onHex: spec.accent.primaryHex))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .background(accent, in: Capsule())
                    .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 2)

                Text(String(format: "%.1fs", remainingSec))
                    .font(.system(size: 11.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(isUrgent ? Color(hex: 0xFDA4AF) : ArcadeTheme.textSecondary)
                    .fixedSize(horizontal: true, vertical: false)
            }

            fuseBar(fraction: fraction, color: fuseColor, height: 4.5)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(isUrgent ? Color(hex: 0x261117) : ArcadeTheme.surfaceRaised)
                .shadow(color: Color.black.opacity(0.34), radius: 10, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isUrgent ? Color(hex: 0xF43F5E, alpha: 0.70) : accent.opacity(0.42), lineWidth: 1.1)
        )
        .offset(x: jitterX)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(spec.spokenInstruction(for: directive.targetValue)), \(Int(ceil(remainingSec))) seconds remaining")
    }

    private func fuseBar(fraction: Double, color: Color, height: CGFloat) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.11))
                Capsule()
                    .fill(color)
                    .frame(width: max(fraction > 0 ? height : 0, geo.size.width * CGFloat(fraction)))
            }
        }
        .frame(height: height)
    }

    private func fuseBarColor(for fraction: Double) -> Color {
        if fraction < 0.28 {
            return Color(hex: 0xF43F5E)
        }
        if fraction < 0.56 {
            return Color(hex: 0xF59E0B)
        }
        return Color(hex: 0x2ED47A)
    }

    // MARK: - Two-Column Tactile Control Deck (Outside TimelineView)

    private func controlDeck(
        controlIds: [UInt8],
        isSixModuleDeck: Bool,
        isCompact: Bool
    ) -> some View {
        let rowStarts = stride(from: 0, to: controlIds.count, by: 2).map { $0 }
        let spacing: CGFloat = isCompact ? 9 : 11

        return VStack(spacing: spacing) {
            ForEach(rowStarts, id: \.self) { startIndex in
                HStack(spacing: spacing) {
                    moduleTile(
                        spec: OverloadCatalog.module(for: controlIds[startIndex]),
                        isSixModuleDeck: isSixModuleDeck,
                        isCompact: isCompact
                    )
                    if startIndex + 1 < controlIds.count {
                        moduleTile(
                            spec: OverloadCatalog.module(for: controlIds[startIndex + 1]),
                            isSixModuleDeck: isSixModuleDeck,
                            isCompact: isCompact
                        )
                    } else {
                        Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overload.controlDeck")
    }

    private func moduleTile(
        spec: OverloadModuleSpec,
        isSixModuleDeck: Bool,
        isCompact: Bool
    ) -> some View {
        let accent = Color(hex: spec.accent.primaryHex)
        let currentValue = viewModel.displayedValue(for: spec.id)
        let isWrongFlash = viewModel.wrongControlFlashId == spec.id
        let isInteractive = viewModel.phase == .playing && viewModel.finalSummary == nil
        let statusText: String
        switch spec.kind {
        case .toggle:
            statusText = currentValue == 1 ? "ON" : "OFF"
        case .level:
            statusText = "LVL \(max(1, min(3, Int(currentValue))))"
        case .press:
            statusText = "READY"
        }

        return ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(isWrongFlash ? Color(hex: 0x33121B) : Color(hex: 0x15171D))
                .overlay(
                    RadialGradient(
                        colors: [accent.opacity(isWrongFlash ? 0.10 : 0.16), Color.clear],
                        center: UnitPoint(x: 0.18, y: 0.12),
                        startRadius: 6,
                        endRadius: 130
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                )
                .shadow(color: Color.black.opacity(0.36), radius: 10, y: 5)

            VStack(alignment: .leading, spacing: isCompact && isSixModuleDeck ? 8 : 12) {
                HStack(spacing: 6) {
                    Image(systemName: spec.symbolName)
                        .font(.system(size: isSixModuleDeck ? 13 : 15, weight: .bold))
                        .foregroundStyle(accent)
                        .frame(width: 22, height: 22)

                    Text(spec.name)
                        .font(.system(size: isSixModuleDeck ? (isCompact ? 15 : 16.5) : (isCompact ? 18 : 20), weight: .black))
                        .fontWidth(.condensed)
                        .foregroundStyle(ArcadeTheme.stageWhite)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)

                    Spacer(minLength: 2)

                    Text(statusText)
                        .font(.system(size: 11, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(accent.opacity(0.92))
                        .fixedSize(horizontal: true, vertical: false)
                }

                Spacer(minLength: 0)

                moduleActuator(
                    spec: spec,
                    currentValue: currentValue,
                    accent: accent,
                    isSixModuleDeck: isSixModuleDeck,
                    isCompact: isCompact,
                    isInteractive: isInteractive
                )
            }
            .padding(isCompact && isSixModuleDeck ? 10 : 12)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    isWrongFlash ? Color(hex: 0xFF5252, alpha: 0.88) : Color.white.opacity(0.14),
                    lineWidth: isWrongFlash ? 1.5 : 1.0
                )
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overload.module.\(spec.id)")
    }

    @ViewBuilder
    private func moduleActuator(
        spec: OverloadModuleSpec,
        currentValue: UInt8,
        accent: Color,
        isSixModuleDeck: Bool,
        isCompact: Bool,
        isInteractive: Bool
    ) -> some View {
        let controlHeight: CGFloat = isSixModuleDeck ? (isCompact ? 48 : 54) : (isCompact ? 62 : 70)

        switch spec.kind {
        case .toggle:
            let isOn = currentValue == 1
            let activeInk = ArcadeTheme.inkColor(onHex: spec.accent.primaryHex)
            Button {
                viewModel.actuateControl(spec.id, newValue: isOn ? 0 : 1)
            } label: {
                HStack {
                    if isOn {
                        Text("ON")
                            .font(.system(size: 15, weight: .black))
                            .fontWidth(.condensed)
                            .foregroundStyle(activeInk)
                        Spacer()
                        Circle()
                            .fill(activeInk.opacity(0.90))
                            .frame(width: 24, height: 24)
                    } else {
                        Circle()
                            .fill(Color.white.opacity(0.42))
                            .frame(width: 24, height: 24)
                        Spacer()
                        Text("OFF")
                            .font(.system(size: 15, weight: .black))
                            .fontWidth(.condensed)
                            .foregroundStyle(ArcadeTheme.textSecondary)
                    }
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity)
                .frame(minHeight: controlHeight)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(isOn ? accent : ArcadeTheme.surfaceWell)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(isOn ? Color.white.opacity(0.42) : accent.opacity(0.32), lineWidth: 1.1)
                )
            }
            .buttonStyle(CartridgePressStyle(depth: 1.5))
            .disabled(!isInteractive)
            .accessibilityLabel("\(spec.name.capitalized) switch, \(isOn ? "on" : "off")")
            .accessibilityHint("Toggles \(spec.name.lowercased()) \(isOn ? "off" : "on")")

        case .level:
            let activeInk = ArcadeTheme.inkColor(onHex: spec.accent.primaryHex)
            HStack(spacing: 6) {
                ForEach([UInt8(1), UInt8(2), UInt8(3)], id: \.self) { level in
                    let isSelected = currentValue == level
                    Button {
                        viewModel.actuateControl(spec.id, newValue: level)
                    } label: {
                        Text("\(level)")
                            .font(.system(size: isSixModuleDeck ? 16 : 18, weight: .black))
                            .fontWidth(.condensed)
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? activeInk : ArcadeTheme.stageWhite)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: controlHeight)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(isSelected ? accent : ArcadeTheme.surfaceWell)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? Color.white.opacity(0.45) : Color.white.opacity(0.16),
                                        lineWidth: 1.0
                                    )
                            )
                    }
                    .buttonStyle(CartridgePressStyle(depth: 1.5))
                    .disabled(!isInteractive)
                    .accessibilityLabel("\(spec.name.capitalized) level \(level)")
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }

        case .press:
            Button {
                viewModel.actuateControl(spec.id, newValue: 1)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: spec.symbolName)
                        .font(.system(size: 14, weight: .bold))
                    Text("TAP")
                        .font(.system(size: 15.5, weight: .black))
                        .fontWidth(.condensed)
                }
                .foregroundStyle(ArcadeTheme.stageWhite)
                .frame(maxWidth: .infinity)
                .frame(minHeight: controlHeight)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [accent.opacity(0.44), Color(hex: spec.accent.deepHex)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .shadow(color: Color.black.opacity(0.30), radius: 8, y: 4)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(accent.opacity(0.72), lineWidth: 1.2)
                )
            }
            .buttonStyle(CartridgePressStyle(depth: 1.5))
            .disabled(!isInteractive)
            .accessibilityLabel("Tap \(spec.name.lowercased())")
        }
    }

    // MARK: - Overlays

    private var pausedOverlay: some View {
        ZStack {
            Color.black.opacity(0.70).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "pause.circle.fill")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(ArcadeTheme.stageWhite)
                Text("Shift paused")
                    .font(.system(size: 24, weight: .black))
                    .fontWidth(.condensed)
                    .foregroundStyle(ArcadeTheme.stageWhite)
                Text("Reactor fuses are held while you step away.")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                    .multilineTextAlignment(.center)
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    viewModel.handleScenePhase(.active)
                } label: {
                    Text("Resume")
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

    private func disconnectOverlay(message: String) -> some View {
        ZStack {
            Color.black.opacity(0.74).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(ArcadeTheme.gold)
                Text(message)
                    .font(.system(size: 20, weight: .black))
                    .fontWidth(.condensed)
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .multilineTextAlignment(.center)
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    performExplicitExit()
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

// MARK: - Procedural Plasma Reactor Core Canvas (Zero Conic Ray Wedges)

private struct OverloadReactorOrbCanvas: View {
    let heat: Double
    let sectorProgress: Double
    let timeSeconds: Double
    let burst: OverloadCoreBurst?

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let radius = min(size.width, size.height) * 0.5
            let coreColor = interpolatedHeatColor(heat)
            let hotEdge = heat >= 0.65 ? Color(hex: 0xFB7185) : Color(hex: 0xFDE68A)

            // Recessed housing track
            let outerR = radius - 3.5
            let outerRect = CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)
            context.stroke(Path(ellipseIn: outerRect), with: .color(Color.white.opacity(0.11)), lineWidth: 4.0)

            // Sector completion progress arc
            if sectorProgress > 0.001 {
                var progressPath = Path()
                progressPath.addArc(
                    center: center,
                    radius: outerR,
                    startAngle: .degrees(-90),
                    endAngle: .degrees(-90 + 360.0 * sectorProgress),
                    clockwise: false
                )
                context.stroke(
                    progressPath,
                    with: .color(coreColor),
                    style: StrokeStyle(lineWidth: 4.2, lineCap: .round)
                )
            }

            // Counter-rotating concentric machined orbital containment rings
            let spinRate = 0.65 + heat * 2.4
            let midR = radius * 0.75
            for seg in 0..<3 {
                let baseDeg = Double(seg) * 120.0 + timeSeconds * 44.0 * spinRate
                var arc = Path()
                arc.addArc(
                    center: center,
                    radius: midR,
                    startAngle: .degrees(baseDeg),
                    endAngle: .degrees(baseDeg + 72.0),
                    clockwise: false
                )
                context.stroke(
                    arc,
                    with: .color(coreColor.opacity(0.55)),
                    style: StrokeStyle(lineWidth: 2.0, lineCap: .round)
                )
            }

            let innerTrackR = radius * 0.61
            for seg in 0..<2 {
                let baseDeg = Double(seg) * 180.0 - timeSeconds * 62.0 * spinRate
                var arc = Path()
                arc.addArc(
                    center: center,
                    radius: innerTrackR,
                    startAngle: .degrees(baseDeg),
                    endAngle: .degrees(baseDeg + 105.0),
                    clockwise: false
                )
                context.stroke(
                    arc,
                    with: .color(Color.white.opacity(0.28)),
                    style: StrokeStyle(lineWidth: 1.4, lineCap: .round)
                )
            }

            // Layered radial plasma core
            let pulse = timeSeconds == 0.0 ? 0.0 : sin(timeSeconds * (3.2 + heat * 5.8)) * (0.04 + heat * 0.03)
            let haloR = radius * CGFloat(0.68 + pulse)
            let haloRect = CGRect(x: center.x - haloR, y: center.y - haloR, width: haloR * 2, height: haloR * 2)
            context.fill(
                Path(ellipseIn: haloRect),
                with: .radialGradient(
                    Gradient(colors: [
                        hotEdge.opacity(0.86),
                        coreColor.opacity(0.68),
                        coreColor.opacity(0.16),
                        Color.clear
                    ]),
                    center: center,
                    startRadius: 2,
                    endRadius: haloR
                )
            )

            // Crisp soft inner plasma rim
            let sphereR = radius * CGFloat(0.45 + pulse * 0.5)
            let sphereRect = CGRect(x: center.x - sphereR, y: center.y - sphereR, width: sphereR * 2, height: sphereR * 2)
            context.stroke(Path(ellipseIn: sphereRect), with: .color(Color.white.opacity(0.42)), lineWidth: 1.0)

            // Transient event feedback ring / inward coolant sparks
            if let burst, timeSeconds > 0 {
                let age = timeSeconds - burst.createdAtSeconds
                let duration = 0.58
                if age >= 0 && age < duration {
                    let t = age / duration
                    let eased = 1.0 - pow(1.0 - t, 3.0)
                    let alpha = (1.0 - eased) * 0.92
                    let burstColor = Color(hex: burst.accentHex)

                    switch burst.kind {
                    case .fixed, .sectorCleared:
                        let ringR = radius * CGFloat(0.42 + eased * 0.54)
                        let rect = CGRect(x: center.x - ringR, y: center.y - ringR, width: ringR * 2, height: ringR * 2)
                        context.stroke(Path(ellipseIn: rect), with: .color(burstColor.opacity(alpha)), lineWidth: CGFloat(2.5 * (1.0 - eased) + 0.8))

                        let particleCount = burst.kind == .sectorCleared ? 8 : 5
                        for i in 0..<particleCount {
                            let angle = Double(i) * (.pi * 2.0 / Double(particleCount)) + Double(burst.id) * 0.7
                            let dist = radius * CGFloat(0.95 - eased * 0.58)
                            let px = center.x + CGFloat(cos(angle)) * dist
                            let py = center.y + CGFloat(sin(angle)) * dist
                            let dotR: CGFloat = 2.6 * CGFloat(1.0 - t * 0.45)
                            let dotRect = CGRect(x: px - dotR, y: py - dotR, width: dotR * 2, height: dotR * 2)
                            context.fill(Path(ellipseIn: dotRect), with: .color(burstColor.opacity(alpha)))
                        }

                    case .expired, .wrongTap:
                        let shockR = radius * CGFloat(0.38 + eased * 0.60)
                        let rect = CGRect(x: center.x - shockR, y: center.y - shockR, width: shockR * 2, height: shockR * 2)
                        context.stroke(Path(ellipseIn: rect), with: .color(Color(hex: 0xFF5252).opacity(alpha)), lineWidth: CGFloat(3.0 * (1.0 - eased) + 1.0))

                    case .reassigned:
                        let pingR = radius * CGFloat(0.50 + eased * 0.42)
                        let rect = CGRect(x: center.x - pingR, y: center.y - pingR, width: pingR * 2, height: pingR * 2)
                        context.stroke(Path(ellipseIn: rect), with: .color(ArcadeTheme.gold.opacity(alpha)), lineWidth: 2.0)
                    }
                }
            }
        }
    }

    private func interpolatedHeatColor(_ value: Double) -> Color {
        let clamped = DeterministicMath.clamp(value, min: 0.0, max: 1.0)
        let r: Double
        let g: Double
        let b: Double
        if clamped < 0.5 {
            let p = clamped / 0.5
            r = 0.22 + (0.96 - 0.22) * p
            g = 0.74 + (0.62 - 0.74) * p
            b = 0.97 + (0.04 - 0.97) * p
        } else {
            let p = (clamped - 0.5) / 0.5
            r = 0.96 + (0.96 - 0.96) * p
            g = 0.62 + (0.25 - 0.62) * p
            b = 0.04 + (0.37 - 0.04) * p
        }
        return Color(red: r, green: g, blue: b)
    }
}

private struct OverloadShakeEffect: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let translation = sin(animatableData * .pi * 5.0) * 6.0
        return ProjectionTransform(CGAffineTransform(translationX: translation, y: 0))
    }
}

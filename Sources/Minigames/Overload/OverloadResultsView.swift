import SwiftUI

/// Shared end-of-shift results summary for OVERLOAD!, highlighting reactor outcome,
/// team metrics, Crew Awards with character portraits, and host/solo rematch controls.
public struct OverloadResultsView: View {
    @ObservedObject var viewModel: OverloadViewModel
    public let summary: OverloadTeamSummary
    public let onPlayAgain: (OverloadConfig) -> Void
    public let onExit: () -> Void

    @State private var selectedDifficulty: Int
    @State private var selectedTargetSectors: Int

    public init(
        viewModel: OverloadViewModel,
        summary: OverloadTeamSummary,
        onPlayAgain: @escaping (OverloadConfig) -> Void,
        onExit: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.summary = summary
        self.onPlayAgain = onPlayAgain
        self.onExit = onExit
        let normalizedShift = viewModel.config.targetSectors == 0 ? 0 : 5
        self._selectedDifficulty = State(initialValue: max(1, min(2, viewModel.config.difficulty)))
        self._selectedTargetSectors = State(initialValue: normalizedShift)
    }

    private var outcomeAccent: Color {
        summary.victory ? ArcadeTheme.mint : Color(hex: 0xF43F5E)
    }

    private var outcomeTitle: String {
        summary.victory ? "REACTOR STABILIZED!" : "MELTDOWN"
    }

    private var outcomeSubtitle: String {
        if summary.victory {
            if viewModel.config.durationSeconds != nil {
                if summary.sectorsCleared == 0 {
                    let fixUnit = summary.totalFixes == 1 ? "fix" : "fixes"
                    return "Timed shift complete · \(summary.totalFixes) \(fixUnit) logged"
                }
                let sectorUnit = summary.sectorsCleared == 1 ? "sector" : "sectors"
                return "Timed shift complete · \(summary.sectorsCleared) \(sectorUnit) cleared"
            }
            let count = max(1, summary.sectorsCleared)
            return count == 1 ? "Sector 1 held cleanly" : "All \(count) sectors held cleanly"
        }
        if summary.sectorsCleared == 0 {
            return "Hull lost in sector \(summary.reachedSector)"
        }
        let unit = summary.sectorsCleared == 1 ? "sector" : "sectors"
        return "\(summary.sectorsCleared) \(unit) cleared · lost in sector \(summary.reachedSector)"
    }

    public var body: some View {
        let isCoop = summary.playerStats.count > 1
        let awards = isCoop ? OverloadCrewAward.compute(from: summary.playerStats) : []

        ZStack {
            ZStack {
                ArcadeTheme.void
                RadialGradient(
                    colors: [
                        outcomeAccent.opacity(0.32),
                        outcomeAccent.opacity(0.08),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.5, y: 0.08),
                    startRadius: 16,
                    endRadius: 340
                )
                StageFilmGrainOverlay(opacity: 0.036)
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    heroOutcomeHeader
                        .padding(.top, 16)

                    metricsBar

                    if isCoop {
                        crewAwardsSection(awards: awards)
                        crewRosterBreakdown
                    } else if let soloStat = summary.playerStats.first {
                        soloShiftSummary(stat: soloStat)
                    }

                    if viewModel.canRestart {
                        rematchSettingsPanel
                    }

                    actionButtons
                        .padding(.top, 4)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 28)
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity)
            }
        }
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overload.resultsView")
    }

    // MARK: - Hero Outcome

    private var heroOutcomeHeader: some View {
        VStack(spacing: 8) {
            Image(systemName: summary.victory ? "checkmark.shield.fill" : "bolt.slash.fill")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(outcomeAccent)
                .frame(width: 60, height: 60)
                .background(outcomeAccent.opacity(0.16), in: Circle())
                .overlay(Circle().strokeBorder(outcomeAccent.opacity(0.45), lineWidth: 1.2))
                .accessibilityHidden(true)

            Text(outcomeTitle)
                .font(.system(size: 33, weight: .black))
                .fontWidth(.condensed)
                .foregroundStyle(ArcadeTheme.stageWhite)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.80)

            Text(outcomeSubtitle)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(ArcadeTheme.textSecondary)
                .multilineTextAlignment(.center)

            Text("\(summary.teamScore)")
                .font(.system(size: 48, weight: .black))
                .fontWidth(.condensed)
                .monospacedDigit()
                .foregroundStyle(ArcadeTheme.stageWhite)
                .padding(.top, 4)
                .accessibilityLabel("Team score \(summary.teamScore)")
        }
    }

    // MARK: - Shift Metrics

    private var metricsBar: some View {
        let totalShields = viewModel.snapshot?.maxShields ?? viewModel.config.maxShields
        return HStack(spacing: 0) {
            metricColumn(value: "\(summary.sectorsCleared)", label: "Cleared")
            verticalDivider
            metricColumn(value: "\(summary.totalFixes)", label: "Fixes")
            verticalDivider
            metricColumn(value: "x\(summary.bestCombo)", label: "Best streak")
            verticalDivider
            metricColumn(value: "\(summary.shieldsRemaining)/\(totalShields)", label: "Shields")
        }
        .padding(.vertical, 14)
        .consolePanel(cornerRadius: 18, fill: ArcadeTheme.surfaceRaised, borderColor: outcomeAccent.opacity(0.28))
    }

    private func metricColumn(value: String, label: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 19, weight: .black))
                .fontWidth(.condensed)
                .monospacedDigit()
                .foregroundStyle(ArcadeTheme.stageWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ArcadeTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
        }
        .frame(maxWidth: .infinity)
    }

    private var verticalDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.12))
            .frame(width: 1, height: 30)
    }

    // MARK: - Crew Awards & Breakdown

    @ViewBuilder
    private func crewAwardsSection(awards: [OverloadCrewAward]) -> some View {
        if !awards.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Crew Awards")
                    .font(.system(size: 19, weight: .black))
                    .fontWidth(.condensed)
                    .foregroundStyle(ArcadeTheme.stageWhite)

                VStack(spacing: 8) {
                    ForEach(awards) { award in
                        let tint = Color(hex: award.accentHex)
                        HStack(spacing: 12) {
                            Image(uiImage: CharacterPortraitCache.portrait(for: award.player.character))
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(width: 36, height: 36)
                                .padding(2)
                                .background(award.player.character.primaryColor.opacity(0.24), in: Circle())
                                .overlay(Circle().strokeBorder(award.player.character.primaryColor, lineWidth: 1.6))

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Image(systemName: award.symbolName)
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundStyle(tint)
                                    Text(award.title)
                                        .font(.system(size: 13.5, weight: .bold))
                                        .foregroundStyle(ArcadeTheme.stageWhite)
                                }
                                Text(award.player.displayName)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(ArcadeTheme.textSecondary)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 6)

                            Text(award.detail)
                                .font(.system(size: 12, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(tint)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(tint.opacity(0.14), in: Capsule())
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(ArcadeTheme.ink, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(tint.opacity(0.30), lineWidth: 1)
                        )
                    }
                }
            }
        }
    }

    private var crewRosterBreakdown: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Crew Log")
                .font(.system(size: 16, weight: .black))
                .fontWidth(.condensed)
                .foregroundStyle(ArcadeTheme.textSecondary)
                .padding(.top, 2)

            VStack(spacing: 0) {
                ForEach(Array(summary.playerStats.enumerated()), id: \.element.id) { index, stat in
                    let isLocal = stat.playerId == viewModel.localPlayerId
                    let accuracy = OverloadCrewAward.accuracyPercent(for: stat)
                    HStack(spacing: 10) {
                        Image(uiImage: CharacterPortraitCache.portrait(for: stat.character))
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 26, height: 26)
                            .background(stat.character.primaryColor.opacity(0.22), in: Circle())

                        Text(isLocal ? "\(stat.displayName) (You)" : stat.displayName)
                            .font(.system(size: 13.5, weight: isLocal ? .bold : .medium))
                            .foregroundStyle(ArcadeTheme.stageWhite)
                            .lineLimit(1)

                        Spacer(minLength: 6)

                        Text("\(stat.fixes) fixes · \(accuracy)%")
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(ArcadeTheme.textSecondary)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)

                    if index + 1 < summary.playerStats.count {
                        Rectangle()
                            .fill(Color.white.opacity(0.08))
                            .frame(height: 1)
                            .padding(.leading, 49)
                    }
                }
            }
            .background(ArcadeTheme.ink, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
        }
    }

    private func soloShiftSummary(stat: OverloadPlayerStat) -> some View {
        let accuracy = OverloadCrewAward.accuracyPercent(for: stat)
        let tightestLabel: String
        if let margin = stat.tightestMarginMs {
            tightestLabel = margin < 1_000
                ? "\(margin) ms"
                : String(format: "%.1fs", Double(margin) / 1_000.0)
        } else {
            tightestLabel = "--"
        }

        return HStack(spacing: 0) {
            metricColumn(value: "\(accuracy)%", label: "Accuracy")
            verticalDivider
            metricColumn(value: tightestLabel, label: "Closest save")
            verticalDivider
            metricColumn(value: "\(viewModel.soloBestScore)", label: "Best score")
            verticalDivider
            metricColumn(value: "S\(max(1, viewModel.soloBestSector))", label: "Best sector")
        }
        .padding(.vertical, 12)
        .background(ArcadeTheme.ink, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        )
    }

    // MARK: - Rematch Options & CTAs

    private var rematchSettingsPanel: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Difficulty")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                Spacer(minLength: 8)
                Picker("Difficulty", selection: $selectedDifficulty) {
                    Text("Normal").tag(1)
                    Text("Hard").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
            }

            HStack {
                Text("Shift")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                Spacer(minLength: 8)
                Picker("Shift", selection: $selectedTargetSectors) {
                    Text("5 Sectors").tag(5)
                    Text("Endless").tag(0)
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
            }
        }
        .padding(14)
        .consolePanel(cornerRadius: 18, fill: ArcadeTheme.surfaceRaised)
    }

    private var actionButtons: some View {
        VStack(spacing: 10) {
            if viewModel.canRestart {
                Button {
                    guard !viewModel.isStartingMatch else { return }
                    ArcadeFeedback.shared.playButtonTap()
                    let nextConfig = OverloadConfig(
                        difficulty: selectedDifficulty,
                        targetSectors: selectedTargetSectors,
                        maxShields: viewModel.config.maxShields,
                        durationSeconds: viewModel.config.durationSeconds
                    )
                    onPlayAgain(nextConfig)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 14, weight: .bold))
                        Text("Launch Again")
                            .font(.system(size: 16, weight: .bold))
                    }
                    .foregroundStyle(ArcadeTheme.stageInk)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 52)
                }
                .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 14))
                .disabled(viewModel.isStartingMatch)
                .opacity(viewModel.isStartingMatch ? 0.6 : 1.0)
                .accessibilityIdentifier("overload.playAgainButton")
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(ArcadeTheme.gold)
                    Text("Waiting for host to launch again")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(ArcadeTheme.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
                .background(ArcadeTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                )
            }

            Button {
                ArcadeFeedback.shared.playButtonTap()
                onExit()
            } label: {
                Text(viewModel.isHost ? "Back to Room" : "Exit")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 48)
            }
            .buttonStyle(StageActionButtonStyle(variant: .secondaryBordered, cornerRadius: 14))
            .accessibilityIdentifier("overload.resultsExitButton")
        }
    }
}

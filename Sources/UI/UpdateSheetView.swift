import SwiftUI
import UIKit

#if APP_STORE_BUILD
/// Clean read-only version and privacy sheet shown in App Store builds without external update links.
public struct UpdateSheetView: View {
    @ObservedObject var updater: GitHubUpdater
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ScaledMetric(relativeTo: .title2) private var titleSize: CGFloat = 26
    @ScaledMetric(relativeTo: .subheadline) private var bodySize: CGFloat = 13.5

    public init(updater: GitHubUpdater) {
        self.updater = updater
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                ConsoleBackdropView()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("MINIGAMES")
                                .font(.system(size: min(titleSize, 34), weight: .black))
                                .fontWidth(.condensed)
                                .foregroundStyle(ArcadeTheme.stageWhite)
                            Text("Version \(updater.installedVersion) (Build \(updater.installedBuild))")
                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(ArcadeTheme.textSecondary)
                        }

                        Divider().overlay(Color.white.opacity(0.10))

                        Text("\(MinigameCatalog.all.count) synced party, co-op, and brain-training games for 1 to 8 players over local Wi-Fi and peer-to-peer Bluetooth, with strictly joined human players and no bots.")
                            .font(.system(size: min(bodySize, 17), weight: .regular))
                            .foregroundStyle(ArcadeTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("Custom portraits, player names, and personal best scores stay on your device or pass directly between nearby room participants during active matches.")
                            .font(.system(size: min(bodySize, 17), weight: .regular))
                            .foregroundStyle(ArcadeTheme.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                    .frame(maxWidth: horizontalSizeClass == .regular ? 720 : .infinity)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.bold)
                        .foregroundStyle(ArcadeTheme.gold)
                        .accessibilityIdentifier("updater.doneButton")
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
#else
/// GitHub release and live OTA asset sheet for sideload builds:
/// 1. Installed vs latest GitHub commit & SHA readout with per-file progress bar.
/// 2. One-tap instant asset sync fetching SHA-256-verified sprites & `game-config.json`.
/// 3. Full `.ipa` update controls (`itms-services://` when signed, in-app `.ipa` download + Open In,
///    SideStore / AltStore / Feather shortcuts, and direct `.ipa` + `source.json` copy buttons).
public struct UpdateSheetView: View {
    @ObservedObject var updater: GitHubUpdater
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ScaledMetric(relativeTo: .headline) private var sectionTitleSize: CGFloat = 14.5
    @ScaledMetric(relativeTo: .footnote) private var bodySize: CGFloat = 12.5
    @ScaledMetric(relativeTo: .caption) private var captionSize: CGFloat = 11.5

    @State private var didCopyIPAURL = false
    @State private var didCopyRepoURL = false
    @State private var copyIPATask: Task<Void, Never>? = nil
    @State private var copyRepoTask: Task<Void, Never>? = nil

    public init(updater: GitHubUpdater) {
        self.updater = updater
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                ConsoleBackdropView()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        instantOTACard
                        ipaSideloadCard

                        if let latest = updater.latestRelease {
                            releaseNotesCard(latest)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: horizontalSizeClass == .regular ? 720 : .infinity)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Update from GitHub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        Task { await updater.checkForUpdates(silent: false) }
                    } label: {
                        if updater.isChecking {
                            ProgressView()
                                .controlSize(.small)
                                .tint(ArcadeTheme.gold)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(ArcadeTheme.textSecondary)
                        }
                    }
                    .disabled(updater.isChecking || updater.isApplyingOTA)
                    .accessibilityLabel("Check GitHub for updates")
                    .accessibilityIdentifier("updater.refreshButton")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.bold)
                        .foregroundStyle(ArcadeTheme.gold)
                        .accessibilityIdentifier("updater.doneButton")
                }
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: updater.otaStatusMessage ?? updater.statusMessage) { _, message in
            if let message, !message.isEmpty, !ArcadeTheme.isUITestQuiesce {
                AccessibilityNotification.Announcement(message).post()
            }
        }
        .task {
            if !ArcadeTheme.isUITestQuiesce
                && !updater.isDownloading
                && !updater.isApplyingOTA {
                await updater.checkForUpdates(silent: true)
            }
        }
        .onDisappear {
            copyIPATask?.cancel()
            copyRepoTask?.cancel()
        }
    }

    // MARK: - 1. GitHub Status Readout & Instant In-App OTA Card

    private var instantOTACard: some View {
        let hasLiveOTA = updater.activeOTAMetadata != nil
        let accent = updater.hasAnyUpdateAvailable ? ArcadeTheme.gold : ArcadeTheme.mint

        return VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
                Text("github.com/\(updater.repoSlug)")
                    .font(.system(size: min(bodySize, 15), weight: .semibold, design: .monospaced))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .minimumScaleFactor(0.82)
                Spacer(minLength: 4)
                if hasLiveOTA {
                    Text("OTA active")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(ArcadeTheme.stageInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(ArcadeTheme.mint, in: Capsule())
                }
            }

            // Build & commit readout box
            VStack(spacing: 7) {
                infoRow(
                    label: "Installed Build",
                    value: updater.installedBuildDisplayLabel,
                    valueColor: ArcadeTheme.textPrimary
                )
                Divider().overlay(Color.white.opacity(0.08))
                infoRow(
                    label: "Latest on GitHub",
                    value: updater.remoteBuildDisplayLabel,
                    valueColor: updater.hasAnyUpdateAvailable ? ArcadeTheme.gold : ArcadeTheme.mint
                )

                Divider().overlay(Color.white.opacity(0.08))

                VStack(alignment: .leading, spacing: 2) {
                    if let commit = updater.latestCommit {
                        (Text("Latest Commit: ").bold().foregroundStyle(ArcadeTheme.textPrimary)
                         + Text(commit.message).foregroundStyle(ArcadeTheme.textSecondary))
                            .font(.system(size: min(bodySize, 15)))
                            .lineLimit(2)
                        if let dateStr = commit.dateString {
                            Text(dateStr)
                                .font(.system(size: max(11, min(captionSize, 14)), weight: .medium))
                                .foregroundStyle(ArcadeTheme.textTertiary)
                        }
                    } else if updater.isChecking {
                        Text("Connecting to GitHub…")
                            .font(.system(size: min(bodySize, 15), weight: .medium))
                            .foregroundStyle(ArcadeTheme.textTertiary)
                    } else {
                        Text("Ready to sync latest sprites & tuning from \(updater.repoSlug).")
                            .font(.system(size: min(bodySize, 15), weight: .regular))
                            .foregroundStyle(ArcadeTheme.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2)

                if updater.isApplyingOTA || updater.otaProgress > 0 {
                    VStack(spacing: 4) {
                        ProgressView(value: updater.otaProgress)
                            .tint(updater.otaProgress >= 1.0 ? ArcadeTheme.mint : ArcadeTheme.gold)
                        HStack {
                            Text(updater.otaProgress >= 1.0 ? "Reloaded" : "Syncing live assets")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(ArcadeTheme.textTertiary)
                            Spacer()
                            Text("\(Int((updater.otaProgress * 100.0).rounded()))%")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(updater.otaProgress >= 1.0 ? ArcadeTheme.mint : ArcadeTheme.gold)
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(12)
            .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
            )

            if let msg = updater.otaStatusMessage ?? updater.statusMessage {
                let isErr = msg.hasPrefix("Update error:") || msg.hasPrefix("Could not") || msg.hasPrefix("Download failed")
                let isSuccess = msg.hasPrefix("Live assets synced") || msg.hasPrefix("Downloaded v")
                let tint: Color = isErr ? ArcadeTheme.coral : (isSuccess ? ArcadeTheme.mint : ArcadeTheme.textTertiary)
                let icon = isErr ? "exclamationmark.triangle.fill" : (isSuccess ? "checkmark.circle.fill" : "info.circle")

                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: icon)
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(tint)
                        .padding(.top, 1)
                        .accessibilityHidden(true)
                    Text(msg)
                        .font(.system(size: min(bodySize, 15.5), weight: .medium))
                        .foregroundStyle(isErr ? ArcadeTheme.textPrimary : ArcadeTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    (isErr ? ArcadeTheme.coral.opacity(0.13) : (isSuccess ? ArcadeTheme.mint.opacity(0.12) : ArcadeTheme.surfaceWell.opacity(0.6))),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isErr || isSuccess ? tint.opacity(0.40) : Color.clear, lineWidth: 1)
                )
                .accessibilityElement(children: .combine)
            }

            if let banner = updater.activeBannerMessage {
                HStack(spacing: 7) {
                    Image(systemName: "megaphone.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(ArcadeTheme.gold)
                        .accessibilityHidden(true)
                    Text(banner)
                        .font(.system(size: min(bodySize, 15), weight: .semibold))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(ArcadeTheme.gold.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            // Primary CTA (always visible above the fold on iPhone SE & iPhone 16 Pro)
            Button {
                ArcadeFeedback.shared.playButtonTap()
                Task { await updater.runInstantOTAUpdate(silent: false) }
            } label: {
                HStack(spacing: 8) {
                    if updater.isApplyingOTA {
                        ProgressView()
                            .controlSize(.small)
                            .tint(ArcadeTheme.stageInk)
                    } else {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 14, weight: .bold))
                    }
                    Text(updater.isApplyingOTA
                         ? "Syncing from GitHub…"
                         : (updater.isOTAUpdateAvailable
                            ? "Install Instant Asset Update"
                            : "Instant In-App Update from GitHub"))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(ArcadeTheme.stageInk)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
            }
            .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 13))
            .disabled(updater.isApplyingOTA)
            .opacity(updater.isApplyingOTA ? 0.72 : 1.0)
            .accessibilityIdentifier("updater.actionButton")

            Text("Syncs portraits & game tuning live from GitHub with no reinstall. Native Swift code updates require the .ipa below.")
                .font(.system(size: max(11, min(captionSize, 14)), weight: .regular))
                .foregroundStyle(ArcadeTheme.textTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Toggle(isOn: $updater.autoSyncAssetsOnLaunch) {
                Text("Auto-sync assets on launch")
                    .font(.system(size: min(bodySize, 16), weight: .semibold))
                    .foregroundStyle(ArcadeTheme.textPrimary)
            }
            .tint(ArcadeTheme.mint)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(ArcadeTheme.surfaceWell.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityIdentifier("updater.autoSyncToggle")

            if hasLiveOTA {
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    updater.revertOTAUpdate()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.uturn.backward.circle")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("Revert to Original Bundled IPA Files")
                            .font(.system(size: min(bodySize, 15.5), weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .foregroundStyle(ArcadeTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
                    .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                    )
                }
                .buttonStyle(CartridgePressStyle(depth: 1))
                .disabled(updater.isApplyingOTA)
                .accessibilityIdentifier("updater.revertOTAButton")
            }
        }
        .padding(16)
        .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised, borderColor: accent.opacity(0.30))
    }

    // MARK: - 2. Sideload / Download Latest .ipa Card

    private var ipaSideloadCard: some View {
        let isDownloadedReady = updater.downloadedIPAURL != nil
            && updater.downloadedVersion == updater.latestRelease?.version
        let latestVer = updater.latestRelease?.version

        return VStack(spacing: 11) {
            HStack(spacing: 6) {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(updater.isUpdateAvailable ? ArcadeTheme.gold : ArcadeTheme.textSecondary)
                    .accessibilityHidden(true)
                Text("Full App Update (.ipa)")
                    .font(.system(size: min(sectionTitleSize, 18), weight: .bold))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                Spacer()
                if let latestVer, updater.isUpdateAvailable {
                    Text("v\(latestVer) new")
                        .font(.system(size: 11, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.stageInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(ArcadeTheme.gold, in: Capsule())
                }
            }

            if updater.isDownloading {
                VStack(spacing: 6) {
                    if updater.expectedBytes > 0 {
                        ProgressView(value: updater.downloadProgress)
                            .tint(ArcadeTheme.gold)
                        HStack {
                            Text("\(Int((updater.downloadProgress * 100.0).rounded()))%")
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(ArcadeTheme.gold)
                            Spacer()
                            Text(updater.formattedDownloadBytes)
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(ArcadeTheme.textSecondary)
                        }
                    } else {
                        ProgressView()
                            .tint(ArcadeTheme.gold)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 4)

                Button(role: .destructive) {
                    ArcadeFeedback.shared.playButtonTap()
                    updater.cancelDownload()
                } label: {
                    Text("Cancel .ipa download")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .background(ArcadeTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(CartridgePressStyle(depth: 1))
                .accessibilityIdentifier("updater.ipaActionButton")
            } else {
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    if isDownloadedReady {
                        updater.openDownloadedIPAInInstaller()
                    } else {
                        updater.performOneTapUpdate()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isDownloadedReady ? "square.and.arrow.up.circle.fill" : "arrow.down.doc.fill")
                            .font(.system(size: 15, weight: .semibold))
                        Text(ipaPrimaryButtonTitle(isDownloadedReady: isDownloadedReady, latestVer: latestVer))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 46)
                    .background(
                        (updater.isUpdateAvailable ? Color.white.opacity(0.16) : ArcadeTheme.surfaceWell),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                updater.isUpdateAvailable ? ArcadeTheme.gold.opacity(0.55) : Color.white.opacity(0.12),
                                lineWidth: 1.2
                            )
                    )
                }
                .buttonStyle(CartridgePressStyle(depth: 1))
                .accessibilityIdentifier("updater.ipaActionButton")

                Text(updater.activeInstallMethodLabel)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ArcadeTheme.textTertiary)
            }

            // Direct sideloader shortcuts (never includes apple-magnifier://)
            HStack(spacing: 8) {
                sideloaderChip(
                    title: "SideStore",
                    url: updater.sideStoreDirectInstallURL ?? updater.sideStoreAddSourceURL
                )
                sideloaderChip(
                    title: "AltStore",
                    url: updater.altStoreDirectInstallURL ?? updater.altStoreAddSourceURL
                )
                sideloaderChip(
                    title: "Feather",
                    url: updater.featherDirectInstallURL ?? updater.repoReleasesURL
                )
            }

            copyRowButton(
                title: didCopyIPAURL ? "Copied .ipa URL" : "Copy direct GitHub .ipa URL",
                tag: ".ipa",
                isCopied: didCopyIPAURL,
                id: "updater.copyIPAButton"
            ) {
                UIPasteboard.general.string = updater.directIPADownloadOrReleasesURL.absoluteString
                didCopyIPAURL = true
                copyIPATask?.cancel()
                copyIPATask = Task {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    guard !Task.isCancelled else { return }
                    didCopyIPAURL = false
                }
            }

            copyRowButton(
                title: didCopyRepoURL ? "Copied repo source" : "Copy store repo URL",
                tag: "source.json",
                isCopied: didCopyRepoURL,
                id: "updater.copyRepoButton"
            ) {
                UIPasteboard.general.string = updater.sourceJSONURL.absoluteString
                didCopyRepoURL = true
                copyRepoTask?.cancel()
                copyRepoTask = Task {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    guard !Task.isCancelled else { return }
                    didCopyRepoURL = false
                }
            }
        }
        .padding(16)
        .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised)
    }

    // MARK: - 3. Release Notes Card

    private func releaseNotesCard(_ latest: GitHubUpdateInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Release notes for v\(latest.version)")
                .font(.system(size: min(sectionTitleSize, 17.5), weight: .bold))
                .monospacedDigit()
                .foregroundStyle(ArcadeTheme.gold)
            Text(latest.releaseNotes)
                .font(.system(size: min(bodySize, 16), weight: .regular))
                .lineSpacing(3)
                .foregroundStyle(ArcadeTheme.textPrimary.opacity(0.90))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised)
    }

    // MARK: - Reusable Compact Rows

    private func infoRow(label: String, value: String, valueColor: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: max(11, min(captionSize, 14.5)), weight: .semibold))
                .foregroundStyle(ArcadeTheme.textSecondary)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: max(11, min(captionSize, 14.5)), weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .truncationMode(.middle)
                .minimumScaleFactor(0.82)
        }
    }

    private func sideloaderChip(title: String, url: URL?) -> some View {
        Button {
            ArcadeFeedback.shared.playButtonTap()
            updater.openURL(url)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .foregroundStyle(ArcadeTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 44)
            .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
            )
        }
        .buttonStyle(CartridgePressStyle(depth: 1))
        .disabled(url == nil)
        .accessibilityLabel("Open update in \(title)")
    }

    private func copyRowButton(
        title: String,
        tag: String,
        isCopied: Bool,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            ArcadeFeedback.shared.playButtonTap()
            action()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isCopied ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.system(size: 12.5, weight: .semibold))
                Text(title)
                    .font(.system(size: min(bodySize, 15), weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Spacer(minLength: 4)
                Text(tag)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(ArcadeTheme.textTertiary)
            }
            .foregroundStyle(isCopied ? ArcadeTheme.mint : ArcadeTheme.textPrimary)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(isCopied ? ArcadeTheme.mint.opacity(0.55) : Color.white.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(CartridgePressStyle(depth: 1))
        .accessibilityIdentifier(id)
    }

    private func ipaPrimaryButtonTitle(isDownloadedReady: Bool, latestVer: String?) -> String {
        if isDownloadedReady, let latestVer {
            return "Install v\(latestVer) in \(updater.detectedFileSignerName ?? "FlareStore")"
        }
        if let latestVer, updater.isUpdateAvailable {
            return "Update to v\(latestVer) (.ipa)"
        }
        if let latestVer {
            return "Download Minigames v\(latestVer).ipa"
        }
        return "Download Latest Minigames.ipa"
    }
}
#endif

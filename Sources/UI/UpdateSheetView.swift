import SwiftUI
import UIKit

/// Refined software-update sheet with live in-app `.ipa` download progress,
/// native iOS OTA (`itms-services://`) support when signed, direct sideloader handoff,
/// and one-tap FlareStore / AltStore source feed copy.
public struct UpdateSheetView: View {
    @ObservedObject var updater: GitHubUpdater
    @Environment(\.dismiss) private var dismiss

    @State private var didCopyRepoURL = false

    public init(updater: GitHubUpdater) {
        self.updater = updater
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                ConsoleBackdropView()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        statusAndActionCard

                        if let latest = updater.latestRelease {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Release notes for v\(latest.version)")
                                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                                    .foregroundStyle(ArcadeTheme.gold)
                                Text(latest.releaseNotes)
                                    .font(.system(size: 13.5, weight: .regular, design: .rounded))
                                    .lineSpacing(3)
                                    .foregroundStyle(ArcadeTheme.textPrimary.opacity(0.90))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(16)
                            .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised)
                        }

                        repoSourceCard
                    }
                    .padding(18)
                }
            }
            .navigationTitle("App updates")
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
        .task {
            if !ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE") && !updater.isDownloading {
                await updater.checkForUpdates(silent: true)
            }
        }
    }

    // MARK: - Single-Button Status & Live Download Card

    private var statusAndActionCard: some View {
        let isDownloadedReady = updater.downloadedIPAURL != nil
            && updater.downloadedVersion == updater.latestRelease?.version
        let accent = updater.isUpdateAvailable ? ArcadeTheme.gold : ArcadeTheme.mint

        return VStack(spacing: 16) {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(accent.opacity(0.18))
                        .frame(width: 54, height: 54)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(accent.opacity(0.45), lineWidth: 1.2)
                        )
                    Image(systemName: updater.isDownloading ? "arrow.down.circle" : (updater.isUpdateAvailable ? "arrow.down.circle.fill" : "checkmark.seal.fill"))
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(accent)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(updater.isDownloading ? "Downloading update…" : (updater.isUpdateAvailable ? "Update available" : "Up to date"))
                        .font(.system(size: 19, weight: .black, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textPrimary)

                    Text("Installed v\(updater.installedVersion) (build \(updater.installedBuild))")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.textSecondary)

                    if let latest = updater.latestRelease, updater.isUpdateAvailable {
                        Text("Latest v\(latest.version)")
                            .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(ArcadeTheme.gold)
                    }
                }
                Spacer()
            }

            if let status = updater.statusMessage {
                Text(status)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(11)
                    .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if updater.isDownloading {
                VStack(spacing: 8) {
                    if updater.expectedBytes > 0 {
                        ProgressView(value: updater.downloadProgress)
                            .tint(ArcadeTheme.gold)
                        HStack {
                            Text("\(Int((updater.downloadProgress * 100.0).rounded()))%")
                                .font(.system(size: 12, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(ArcadeTheme.gold)
                            Spacer()
                            Text(updater.formattedDownloadBytes)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(ArcadeTheme.textSecondary)
                        }
                    } else {
                        ProgressView()
                            .tint(ArcadeTheme.gold)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }

                Button(role: .destructive) {
                    ArcadeFeedback.shared.playButtonTap()
                    updater.cancelDownload()
                } label: {
                    Text("Cancel download")
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                }
                .buttonStyle(
                    TactileKeycapStyle(
                        fill: ArcadeTheme.surfaceElevated,
                        lipColor: ArcadeTheme.void,
                        cornerRadius: 15,
                        lipHeight: 3,
                        topRimOpacity: 0.16
                    )
                )
                .accessibilityIdentifier("updater.actionButton")
            } else if updater.isUpdateAvailable, let latest = updater.latestRelease {
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    if isDownloadedReady {
                        updater.openDownloadedIPAInInstaller()
                    } else {
                        updater.performOneTapUpdate()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isDownloadedReady ? "square.and.arrow.up.circle.fill" : "arrow.down.circle.fill")
                            .font(.system(size: 18, weight: .bold))
                        Text(isDownloadedReady
                             ? "Install v\(latest.version) in \(updater.detectedFileSignerName ?? "FlareStore")"
                             : "Update to v\(latest.version)")
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .font(.system(size: 16, weight: .black, design: .rounded))
                    .foregroundStyle(ArcadeTheme.inkOnGold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                }
                .buttonStyle(
                    TactileKeycapStyle(
                        fill: ArcadeTheme.goldButtonGradient,
                        lipColor: ArcadeTheme.goldLip,
                        cornerRadius: 16,
                        lipHeight: 4
                    )
                )
                .accessibilityIdentifier("updater.actionButton")

                Text(updater.activeInstallMethodLabel)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textTertiary)
            } else {
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    Task { await updater.checkForUpdates(silent: false) }
                } label: {
                    HStack(spacing: 8) {
                        if updater.isChecking {
                            ProgressView().tint(ArcadeTheme.inkOnGold)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 14, weight: .black))
                        }
                        Text(updater.isChecking ? "Checking…" : "Check for updates")
                    }
                    .font(.system(size: 16, weight: .black, design: .rounded))
                    .foregroundStyle(ArcadeTheme.inkOnGold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }
                .buttonStyle(
                    TactileKeycapStyle(
                        fill: ArcadeTheme.goldButtonGradient,
                        lipColor: ArcadeTheme.goldLip,
                        cornerRadius: 16,
                        lipHeight: 4
                    )
                )
                .disabled(updater.isChecking)
                .accessibilityIdentifier("updater.actionButton")
            }
        }
        .padding(18)
        .consolePanel(cornerRadius: 22, fill: ArcadeTheme.surfaceRaised, borderColor: accent.opacity(0.32))
    }

    // MARK: - FlareStore / AltStore Source Feed Card

    private var repoSourceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Store repo source")
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .foregroundStyle(ArcadeTheme.textPrimary)

            Text("Add this feed once in FlareStore, AltStore, or SideStore to see new releases automatically.")
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(ArcadeTheme.textSecondary)

            Button {
                ArcadeFeedback.shared.playButtonTap()
                UIPasteboard.general.string = updater.sourceJSONURL.absoluteString
                didCopyRepoURL = true
                Task {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    didCopyRepoURL = false
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: didCopyRepoURL ? "checkmark.circle.fill" : "doc.on.doc")
                        .font(.system(size: 13, weight: .bold))
                    Text(didCopyRepoURL ? "Copied to clipboard" : "Copy repo URL")
                        .font(.system(size: 13.5, weight: .heavy, design: .rounded))
                    Spacer()
                    Text("source.json")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(ArcadeTheme.textTertiary)
                }
                .foregroundStyle(didCopyRepoURL ? ArcadeTheme.mint : ArcadeTheme.textPrimary)
                .padding(.horizontal, 13)
                .padding(.vertical, 11)
                .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(didCopyRepoURL ? ArcadeTheme.mint.opacity(0.55) : ArcadeTheme.cardBorder, lineWidth: 1)
                )
            }
            .buttonStyle(CartridgePressStyle(depth: 1.5))
            .accessibilityIdentifier("updater.copyRepoButton")
        }
        .padding(16)
        .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised)
    }
}

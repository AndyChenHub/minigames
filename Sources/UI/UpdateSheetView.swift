import SwiftUI
import UIKit

/// Minimal one-tap GitHub App Update sheet with live in-app `.ipa` download progress,
/// native iOS OTA (`itms-services://`) support when signed, direct sideloader handoff,
/// and automatic "Open In FlareStore / Signer" presentation once downloaded.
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
                ArcadeTheme.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        statusAndActionCard

                        if let latest = updater.latestRelease {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("What's New in v\(latest.version)", systemImage: "sparkles")
                                    .font(.system(size: 15, weight: .black, design: .rounded))
                                    .foregroundStyle(ArcadeTheme.gold)
                                Text(latest.releaseNotes)
                                    .font(.system(size: 14, weight: .regular, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.88))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(16)
                            .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 20).stroke(ArcadeTheme.cardBorder, lineWidth: 1))
                        }

                        repoSourceCard
                    }
                    .padding(18)
                }
            }
            .navigationTitle("App Updates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.bold)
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

        return VStack(spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(updater.isUpdateAvailable ? ArcadeTheme.gold.opacity(0.22) : ArcadeTheme.mint.opacity(0.18))
                        .frame(width: 54, height: 54)
                    Image(systemName: updater.isDownloading ? "arrow.down.circle" : (updater.isUpdateAvailable ? "arrow.down.circle.fill" : "checkmark.seal.fill"))
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(updater.isUpdateAvailable ? ArcadeTheme.gold : ArcadeTheme.mint)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(updater.isDownloading ? "Downloading Update…" : (updater.isUpdateAvailable ? "Update Available!" : "Up to Date"))
                        .font(.system(size: 20, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                    Text("Installed: v\(updater.installedVersion) (Build \(updater.installedBuild))")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.72))
                    if let latest = updater.latestRelease, updater.isUpdateAvailable {
                        Text("New Version: v\(latest.version)")
                            .font(.system(size: 13, weight: .black, design: .monospaced))
                            .foregroundStyle(ArcadeTheme.gold)
                    }
                }
                Spacer()
            }

            if let status = updater.statusMessage {
                Text(status)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.84))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if updater.isDownloading {
                VStack(spacing: 8) {
                    if updater.expectedBytes > 0 {
                        ProgressView(value: updater.downloadProgress)
                            .tint(ArcadeTheme.gold)
                        HStack {
                            Text("\(Int((updater.downloadProgress * 100.0).rounded()))%")
                                .font(.system(size: 12, weight: .black, design: .monospaced))
                                .foregroundStyle(ArcadeTheme.gold)
                            Spacer()
                            Text(updater.formattedDownloadBytes)
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.72))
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
                    Text("Cancel Download")
                        .font(.system(size: 15, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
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
                            .font(.system(size: 18, weight: .black))
                        Text(isDownloadedReady
                             ? "Install v\(latest.version) in \(updater.detectedFileSignerName ?? "FlareStore")"
                             : "Update to v\(latest.version)")
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .font(.system(size: 17, weight: .black, design: .rounded))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(ArcadeTheme.goldButtonGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .accessibilityIdentifier("updater.actionButton")

                Text(updater.activeInstallMethodLabel)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.58))
            } else {
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    Task { await updater.checkForUpdates(silent: false) }
                } label: {
                    HStack(spacing: 8) {
                        if updater.isChecking {
                            ProgressView().tint(.black)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text(updater.isChecking ? "Checking..." : "Check for Updates")
                    }
                    .font(.system(size: 16, weight: .black, design: .rounded))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(ArcadeTheme.goldButtonGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .disabled(updater.isChecking)
                .accessibilityIdentifier("updater.actionButton")
            }
        }
        .padding(18)
        .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(ArcadeTheme.cardBorder, lineWidth: 1))
    }

    // MARK: - FlareStore / AltStore / SideStore Repo Feed Copy Card

    private var repoSourceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("FlareStore / AltStore Repo Feed", systemImage: "shippingbox.fill")
                    .font(.system(size: 13, weight: .black, design: .rounded))
                    .foregroundStyle(ArcadeTheme.sky)
                Spacer()
            }

            Text("Add this source once in FlareStore → Sources to see every new GitHub build and install with one tap inside FlareStore.")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.68))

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
                    Image(systemName: didCopyRepoURL ? "checkmark.circle.fill" : "doc.on.doc.fill")
                        .font(.system(size: 13, weight: .bold))
                    Text(didCopyRepoURL ? "Repo URL Copied!" : "Copy Repo URL")
                        .font(.system(size: 13, weight: .black, design: .rounded))
                    Spacer()
                    Text("source.json")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .foregroundStyle(didCopyRepoURL ? ArcadeTheme.mint : .white)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
            }
            .accessibilityIdentifier("updater.copyRepoButton")
        }
        .padding(16)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.09), lineWidth: 1))
    }
}

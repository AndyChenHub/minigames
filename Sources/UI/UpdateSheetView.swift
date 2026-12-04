import SwiftUI

/// Minimal one-button GitHub App Update sheet — zero manual installer options.
/// When a newer release is available on GitHub, tapping the single Update button updates immediately.
public struct UpdateSheetView: View {
    @ObservedObject var updater: GitHubUpdater
    @Environment(\.dismiss) private var dismiss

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
            if !ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE") {
                await updater.checkForUpdates(silent: true)
            }
        }
    }

    // MARK: - Single-Button Status Card

    private var statusAndActionCard: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(updater.isUpdateAvailable ? ArcadeTheme.gold.opacity(0.22) : ArcadeTheme.mint.opacity(0.18))
                        .frame(width: 54, height: 54)
                    Image(systemName: updater.isUpdateAvailable ? "arrow.down.circle.fill" : "checkmark.seal.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(updater.isUpdateAvailable ? ArcadeTheme.gold : ArcadeTheme.mint)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(updater.isUpdateAvailable ? "Update Available!" : "Up to Date")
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
                    .foregroundStyle(.white.opacity(0.82))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if updater.isUpdateAvailable, let latest = updater.latestRelease {
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    updater.performOneTapUpdate()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 18, weight: .black))
                        Text("Update to v\(latest.version)")
                    }
                    .font(.system(size: 17, weight: .black, design: .rounded))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(ArcadeTheme.goldButtonGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .accessibilityIdentifier("updater.actionButton")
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
}

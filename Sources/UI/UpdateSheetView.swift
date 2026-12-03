import SwiftUI
import UIKit

/// Straight-from-GitHub Update Center supporting SideStore, AltStore, TrollStore, and direct .IPA download.
public struct UpdateSheetView: View {
    @ObservedObject var updater: GitHubUpdater
    @Environment(\.dismiss) private var dismiss
    @State private var copiedSource = false

    public init(updater: GitHubUpdater) {
        self.updater = updater
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                ArcadeTheme.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        // Current Version Status Card
                        VStack(spacing: 12) {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle()
                                        .fill(updater.isUpdateAvailable ? ArcadeTheme.gold.opacity(0.22) : ArcadeTheme.mint.opacity(0.18))
                                        .frame(width: 52, height: 52)
                                    Image(systemName: updater.isUpdateAvailable ? "arrow.down.circle.fill" : "checkmark.seal.fill")
                                        .font(.system(size: 26, weight: .bold))
                                        .foregroundStyle(updater.isUpdateAvailable ? ArcadeTheme.gold : ArcadeTheme.mint)
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(updater.isUpdateAvailable ? "Update Available!" : "GitHub Auto-Updater")
                                        .font(.system(size: 19, weight: .black, design: .rounded))
                                        .foregroundStyle(.white)
                                    Text("Installed: v\(updater.installedVersion) (Build \(updater.installedBuild))")
                                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.7))
                                    if let latest = updater.latestRelease {
                                        Text("Latest on GitHub: v\(latest.version) (Build \(latest.buildNumber))")
                                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                                            .foregroundStyle(updater.isUpdateAvailable ? ArcadeTheme.gold : ArcadeTheme.mint)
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

                            Button {
                                Task { await updater.checkForUpdates(silent: false) }
                            } label: {
                                HStack {
                                    if updater.isChecking {
                                        ProgressView().tint(.black)
                                    } else {
                                        Image(systemName: "arrow.clockwise")
                                    }
                                    Text(updater.isChecking ? "Checking GitHub..." : "Check GitHub Now")
                                }
                                .font(.system(size: 15, weight: .black, design: .rounded))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(ArcadeTheme.goldButtonGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .disabled(updater.isChecking)
                            .accessibilityIdentifier("updater.checkNowButton")
                        }
                        .padding(16)
                        .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20).stroke(ArcadeTheme.cardBorder, lineWidth: 1))

                        // Release Notes from GitHub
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

                        // One-Tap Straight-from-GitHub Update Options
                        VStack(alignment: .leading, spacing: 12) {
                            Text("UPDATE STRAIGHT FROM GITHUB")
                                .font(.system(size: 12, weight: .black, design: .rounded))
                                .tracking(1.4)
                                .foregroundStyle(.white.opacity(0.6))

                            updateActionButton(
                                title: "Update via SideStore",
                                subtitle: "Adds GitHub Pages source for 1-tap wireless updates",
                                icon: "bolt.shield.fill",
                                accent: ArcadeTheme.sky,
                                badge: updater.canOpenSideStore ? "Installed" : nil
                            ) {
                                updater.openURL(updater.sideStoreAddSourceURL)
                            }

                            updateActionButton(
                                title: "Update via AltStore",
                                subtitle: "Subscribe to automatic GitHub release feed",
                                icon: "square.and.arrow.down.on.square.fill",
                                accent: ArcadeTheme.mint,
                                badge: updater.canOpenAltStore ? "Installed" : nil
                            ) {
                                updater.openURL(updater.altStoreAddSourceURL)
                            }

                            if let trollURL = updater.trollStoreDirectInstallURL {
                                updateActionButton(
                                    title: "Instant Install via TrollStore",
                                    subtitle: "Downloads latest .IPA straight from GitHub Release",
                                    icon: "flame.fill",
                                    accent: ArcadeTheme.coral,
                                    badge: updater.canOpenTrollStore ? "Installed" : nil
                                ) {
                                    updater.openURL(trollURL)
                                }
                            }

                            updateActionButton(
                                title: "Download Latest .IPA Directly",
                                subtitle: "Open GitHub Release / Web Install Portal in Safari",
                                icon: "safari.fill",
                                accent: ArcadeTheme.gold,
                                badge: nil
                            ) {
                                updater.openURL(updater.latestRelease?.ipaDownloadURL ?? updater.installPortalURL)
                            }

                            Button {
                                UIPasteboard.general.string = updater.sourceJSONURL.absoluteString
                                copiedSource = true
                                ArcadeFeedback.shared.playButtonTap()
                                Task {
                                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                                    copiedSource = false
                                }
                            } label: {
                                HStack {
                                    Image(systemName: copiedSource ? "checkmark.circle.fill" : "doc.on.doc")
                                    Text(copiedSource ? "Copied Source JSON URL!" : "Copy GitHub Source URL")
                                }
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }

                            Text(updater.sourceJSONURL.absoluteString)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.45))
                                .frame(maxWidth: .infinity, alignment: .center)
                                .textSelection(.enabled)
                        }
                        .padding(16)
                        .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20).stroke(ArcadeTheme.cardBorder, lineWidth: 1))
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

    private func updateActionButton(
        title: String,
        subtitle: String,
        icon: String,
        accent: Color,
        badge: String?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(accent)
                    .frame(width: 40, height: 40)
                    .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        if let badge {
                            Text(badge)
                                .font(.system(size: 10, weight: .black, design: .rounded))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(ArcadeTheme.mint, in: Capsule())
                        }
                    }
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.65))
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .padding(12)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

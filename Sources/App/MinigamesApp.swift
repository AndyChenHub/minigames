import SwiftUI

@main
public struct MinigamesApp: App {
    @StateObject private var appState = AppState()

    public init() {}

    public var body: some Scene {
        WindowGroup {
            HomeView(
                appState: appState,
                faceStore: appState.faceStore,
                updater: appState.updater,
                p2p: appState.p2pSession
            )
            .task {
                // Quietly check GitHub for newer releases on launch
                await appState.updater.checkForUpdates(silent: true)
            }
        }
    }
}

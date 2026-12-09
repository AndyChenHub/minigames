import SwiftUI

@main
public struct MinigamesApp: App {
    @StateObject private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    public init() {}

    public var body: some Scene {
        WindowGroup {
            HomeView(
                appState: appState,
                faceStore: appState.faceStore,
                updater: appState.updater,
                p2p: appState.p2pSession
            )
            .onChange(of: scenePhase) { _, newPhase in
                appState.handleScenePhase(newPhase)
            }
            #if !APP_STORE_BUILD
            .task {
                if !ArcadeTheme.isUITestQuiesce {
                    await appState.updater.checkForUpdates(silent: true)
                }
            }
            #endif
        }
    }
}

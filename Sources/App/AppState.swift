import SwiftUI

/// Root application state connecting FaceStore, P2PMultiplayerSession, GitHubUpdater, and WantedViewModel.
@MainActor
public final class AppState: ObservableObject {
    public let faceStore: FaceStore
    public let p2pSession: P2PMultiplayerSession
    public let updater: GitHubUpdater
    public let wantedViewModel: WantedViewModel

    @Published public var isShowingLobby: Bool = false
    @Published public var isShowingWantedGame: Bool = false
    public private(set) var isTransitioningToMatch: Bool = false

    public init() {
        let store = FaceStore()
        let session = P2PMultiplayerSession(faceStore: store)
        let githubUpdater = GitHubUpdater()
        let wantedVM = WantedViewModel(faceStore: store, p2pSession: session)

        self.faceStore = store
        self.p2pSession = session
        self.updater = githubUpdater
        self.wantedViewModel = wantedVM

        // Automatically transition joined peers straight into Wanted! when the Host starts the match
        session.onMatchStarted = { [weak self] epoch, config, deck, standings in
            guard let self else { return }
            self.wantedViewModel.attachAsMultiplayerClient(
                epoch: epoch,
                config: config,
                deck: deck,
                initialStandings: standings
            )
            self.presentWantedGameSafely()
        }

        session.onReturnToLobby = { [weak self] _ in
            self?.isShowingWantedGame = false
        }
    }

    public func launchSoloWanted() {
        p2pSession.disconnect()
        wantedViewModel.startSoloArcade()
        presentWantedGameSafely()
    }

    public func launchHostMultiplayerWanted() {
        wantedViewModel.startMultiplayerAsHost()
        presentWantedGameSafely()
    }

    public func handleLobbySheetDismissed() {
        if !isTransitioningToMatch && !isShowingWantedGame && p2pSession.phase != .inMatch {
            p2pSession.disconnect()
        }
    }

    public func dismissGame() {
        isShowingWantedGame = false
        isTransitioningToMatch = false
    }

    private func presentWantedGameSafely() {
        if isShowingWantedGame { return }
        if isShowingLobby {
            isTransitioningToMatch = true
            isShowingLobby = false
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 340_000_000)
                guard let self else { return }
                self.isShowingWantedGame = true
                self.isTransitioningToMatch = false
            }
        } else {
            isShowingWantedGame = true
        }
    }
}

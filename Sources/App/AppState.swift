import SwiftUI

/// Root application state connecting FaceStore, P2PMultiplayerSession, GitHubUpdater,
/// and all registered minigame ViewModels (Wanted! and Timber!).
@MainActor
public final class AppState: ObservableObject {
    public let faceStore: FaceStore
    public let p2pSession: P2PMultiplayerSession
    public let updater: GitHubUpdater
    public let wantedViewModel: WantedViewModel
    public let timberViewModel: TimberViewModel

    @Published public var isShowingLobby: Bool = false
    @Published public var activeGame: MinigameID? = nil
    public private(set) var isTransitioningToMatch: Bool = false

    public init() {
        let store = FaceStore()
        let session = P2PMultiplayerSession(faceStore: store)
        let githubUpdater = GitHubUpdater()
        let wantedVM = WantedViewModel(faceStore: store, p2pSession: session)
        let timberVM = TimberViewModel(p2pSession: session)

        self.faceStore = store
        self.p2pSession = session
        self.updater = githubUpdater
        self.wantedViewModel = wantedVM
        self.timberViewModel = timberVM

        // Automatically transition joined peers straight into Wanted! when Host starts
        session.onMatchStarted = { [weak self] epoch, config, deck, standings in
            guard let self else { return }
            self.wantedViewModel.attachAsMultiplayerClient(
                epoch: epoch,
                config: config,
                deck: deck,
                initialStandings: standings
            )
            self.presentGameSafely(.wanted)
        }

        // Automatically transition joined peers straight into Timber! when Host starts
        session.onTimberMatchStarted = { [weak self] payload in
            guard let self else { return }
            self.timberViewModel.attachAsMultiplayerClient(payload)
            self.presentGameSafely(.timber)
        }

        session.onReturnToLobby = { [weak self] _ in
            self?.activeGame = nil
        }
    }

    public func openLobby(for game: MinigameID) {
        p2pSession.selectedGame = game
        isShowingLobby = true
    }

    public func launchSoloWanted() {
        p2pSession.disconnect()
        wantedViewModel.startSoloArcade()
        presentGameSafely(.wanted)
    }

    public func launchSoloTimber() {
        p2pSession.disconnect()
        timberViewModel.startSoloSprint()
        presentGameSafely(.timber)
    }

    public func launchHostMultiplayerGame() {
        switch p2pSession.selectedGame {
        case .wanted:
            wantedViewModel.startMultiplayerAsHost()
            presentGameSafely(.wanted)
        case .timber:
            timberViewModel.startMultiplayerAsHost()
            presentGameSafely(.timber)
        }
    }

    public func handleLobbySheetDismissed() {
        if !isTransitioningToMatch && activeGame == nil && p2pSession.phase != .inMatch {
            p2pSession.disconnect()
        }
    }

    public func dismissGame() {
        activeGame = nil
        isTransitioningToMatch = false
    }

    private func presentGameSafely(_ game: MinigameID) {
        if activeGame == game { return }
        if isShowingLobby {
            isTransitioningToMatch = true
            isShowingLobby = false
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 340_000_000)
                guard let self else { return }
                self.activeGame = game
                self.isTransitioningToMatch = false
            }
        } else {
            activeGame = game
        }
    }
}

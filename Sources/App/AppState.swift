import SwiftUI

public enum LobbyEntryMode: Equatable, Sendable {
    case createRoom
    case joinRoom
}

/// Root application state connecting FaceStore, P2PMultiplayerSession, GitHubUpdater,
/// and all registered minigame ViewModels (Wanted!, Timber!, Mathletics, and 12 Brain Training games).
@MainActor
public final class AppState: ObservableObject {
    public let faceStore: FaceStore
    public let p2pSession: P2PMultiplayerSession
    public let updater: GitHubUpdater
    public let wantedViewModel: WantedViewModel
    public let timberViewModel: TimberViewModel
    public let mathleticsViewModel: MathleticsViewModel
    public let brainSession: BrainSessionViewModel

    @Published public var isShowingLobby: Bool = false
    @Published public var lobbyEntryMode: LobbyEntryMode = .createRoom
    @Published public var activeGame: MinigameID? = nil
    public private(set) var isTransitioningToMatch: Bool = false

    public init() {
        let store = FaceStore()
        let session = P2PMultiplayerSession(faceStore: store)
        let githubUpdater = GitHubUpdater()
        let wantedVM = WantedViewModel(faceStore: store, p2pSession: session)
        let timberVM = TimberViewModel(p2pSession: session)
        let mathleticsVM = MathleticsViewModel(p2pSession: session)
        let brainVM = BrainSessionViewModel(p2pSession: session)

        self.faceStore = store
        self.p2pSession = session
        self.updater = githubUpdater
        self.wantedViewModel = wantedVM
        self.timberViewModel = timberVM
        self.mathleticsViewModel = mathleticsVM
        self.brainSession = brainVM

        // Immediately reload in-memory portrait caches when an OTA asset sync or revert completes
        githubUpdater.onOTAAssetsChanged = { [weak store] in
            CharacterPortraitCache.invalidateAll()
            store?.reloadBuiltinFaces()
        }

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

        // Automatically transition joined peers straight into Mathletics when Host starts
        session.onMathleticsMatchStarted = { [weak self] payload in
            guard let self else { return }
            self.mathleticsViewModel.attachAsMultiplayerClient(payload)
            self.presentGameSafely(.mathletics)
        }

        // Automatically transition joined peers straight into Lumosity / DS Brain Age races when Host starts
        session.onBrainMatchStarted = { [weak self] payload in
            guard let self, payload.gameId.isBrainTraining else { return }
            self.brainSession.attachAsMultiplayerClient(payload)
            self.presentGameSafely(payload.gameId)
        }

        session.onReturnToLobby = { [weak self] _ in
            guard let self else { return }
            self.brainSession.cancelActiveMatch()
            self.activeGame = nil
            self.reopenLobbyIfStillConnected()
        }
    }

    // MARK: - Clear 3-Way Entry Points: Create a Room, Join a Room, Play Solo

    public func openCreateRoom(defaultGame: MinigameID? = nil) {
        if let defaultGame {
            p2pSession.selectedGame = defaultGame
        }
        lobbyEntryMode = .createRoom
        if p2pSession.role != .host || p2pSession.phase == .idle {
            p2pSession.hostRoom()
        }
        isShowingLobby = true
    }

    public func openJoinRoom() {
        lobbyEntryMode = .joinRoom
        if p2pSession.role != .client || p2pSession.phase == .idle {
            p2pSession.startBrowsing()
        }
        isShowingLobby = true
    }

    public func openActiveRoom() {
        if p2pSession.role == .host {
            lobbyEntryMode = .createRoom
        } else if p2pSession.role == .client {
            lobbyEntryMode = .joinRoom
        }
        isShowingLobby = true
    }

    public func openLobby(for game: MinigameID) {
        openCreateRoom(defaultGame: game)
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

    public func launchSoloMathletics() {
        p2pSession.disconnect()
        mathleticsViewModel.startSolo()
        presentGameSafely(.mathletics)
    }

    public func launchSoloBrainGame(_ gameId: MinigameID, config: BrainMatchConfig = .standard) {
        guard gameId.isBrainTraining else { return }
        p2pSession.disconnect()
        let resolvedConfig = brainSession.preferredSoloConfig(for: gameId, base: config)
        brainSession.startSolo(gameId: gameId, config: resolvedConfig)
        presentGameSafely(gameId)
    }

    public func launchHostMultiplayerGame() {
        switch p2pSession.selectedGame {
        case .wanted:
            wantedViewModel.startMultiplayerAsHost()
            presentGameSafely(.wanted)
        case .timber:
            timberViewModel.startMultiplayerAsHost()
            presentGameSafely(.timber)
        case .mathletics:
            mathleticsViewModel.startMultiplayerAsHost()
            presentGameSafely(.mathletics)
        case .speedMatch, .memoryMatrix, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow,
             .lowToHigh, .headCount, .triangleMath, .connectMaze, .numberCruncher, .timeLapse:
            let selected = p2pSession.selectedGame
            brainSession.startMultiplayerAsHost(gameId: selected)
            presentGameSafely(selected)
        }
    }

    public func handleLobbySheetDismissed() {
        if !isTransitioningToMatch && activeGame == nil && p2pSession.phase != .inMatch {
            p2pSession.disconnect()
        }
    }

    public func dismissGame() {
        let shouldReturnToRoom = (p2pSession.role != .idle && p2pSession.phase == .inLobby)
        activeGame = nil
        isTransitioningToMatch = false
        if shouldReturnToRoom {
            reopenLobbyIfStillConnected()
        }
    }

    private func reopenLobbyIfStillConnected() {
        guard p2pSession.role != .idle && p2pSession.phase == .inLobby else { return }
        lobbyEntryMode = (p2pSession.role == .host) ? .createRoom : .joinRoom
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 360_000_000)
            guard let self, self.activeGame == nil, self.p2pSession.phase == .inLobby else { return }
            self.isShowingLobby = true
        }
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

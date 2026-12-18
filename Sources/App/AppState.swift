import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

public enum LobbyEntryMode: Equatable, Sendable {
    case createRoom
    case joinRoom
}

/// Root application state connecting FaceStore, P2PMultiplayerSession, GitHubUpdater,
/// and all registered minigame ViewModels across 18 titles.
@MainActor
public final class AppState: ObservableObject {
    public let faceStore: FaceStore
    public let p2pSession: P2PMultiplayerSession
    public let updater: GitHubUpdater
    public let wantedViewModel: WantedViewModel
    public let timberViewModel: TimberViewModel
    public let colorDropViewModel: ColorDropViewModel
    public let mathleticsViewModel: MathleticsViewModel
    public let overloadViewModel: OverloadViewModel
    public let starSnatchViewModel: StarSnatchViewModel
    public let brainSession: BrainSessionViewModel

    @Published public var isShowingLobby: Bool = false
    @Published public var lobbyEntryMode: LobbyEntryMode = .createRoom
    @Published public var setupGame: MinigameID? = nil
    @Published public var activeGame: MinigameID? = nil
    @Published public private(set) var isTransitioningToMatch: Bool = false

    private var pendingPresentationTask: Task<Void, Never>?
    private var pendingReopenLobbyTask: Task<Void, Never>?
    private var pendingGameToPresent: (game: MinigameID, requiresActiveMatch: Bool)?
    private var pendingLobbyGameAfterSetup: MinigameID? = nil
    private var currentScenePhase: ScenePhase = .active

    public init() {
        let store = FaceStore()
        let session = P2PMultiplayerSession(faceStore: store)
        let githubUpdater = GitHubUpdater()
        let wantedVM = WantedViewModel(faceStore: store, p2pSession: session)
        let timberVM = TimberViewModel(p2pSession: session)
        let colorDropVM = ColorDropViewModel(p2pSession: session)
        let mathleticsVM = MathleticsViewModel(p2pSession: session)
        let overloadVM = OverloadViewModel(p2pSession: session)
        let starSnatchVM = StarSnatchViewModel(p2pSession: session)
        let brainVM = BrainSessionViewModel(p2pSession: session)

        self.faceStore = store
        self.p2pSession = session
        self.updater = githubUpdater
        self.wantedViewModel = wantedVM
        self.timberViewModel = timberVM
        self.colorDropViewModel = colorDropVM
        self.mathleticsViewModel = mathleticsVM
        self.overloadViewModel = overloadVM
        self.starSnatchViewModel = starSnatchVM
        self.brainSession = brainVM

        // Immediately reload in-memory portrait caches when an OTA asset sync or revert completes
        githubUpdater.onOTAAssetsChanged = { [weak store] in
            CharacterPortraitCache.invalidateAll()
            store?.reloadBuiltinFaces()
        }

        session.onMatchStarted = { [weak self] epoch, config, deck, standings, initialRound in
            guard let self else { return }
            self.wantedViewModel.attachAsMultiplayerClient(
                epoch: epoch,
                config: config,
                deck: deck,
                initialStandings: standings,
                initialRound: initialRound
            )
            self.presentGameSafely(.wanted, requiresActiveMatch: true)
        }

        session.onTimberMatchStarted = { [weak self] payload in
            guard let self else { return }
            self.timberViewModel.attachAsMultiplayerClient(payload)
            self.presentGameSafely(.timber, requiresActiveMatch: true)
        }

        session.onColorDropMatchStarted = { [weak self] payload in
            guard let self else { return }
            self.colorDropViewModel.attachAsMultiplayerClient(payload)
            self.presentGameSafely(.colorDrop, requiresActiveMatch: true)
        }

        session.onMathleticsMatchStarted = { [weak self] payload in
            guard let self else { return }
            self.mathleticsViewModel.attachAsMultiplayerClient(payload)
            self.presentGameSafely(.mathletics, requiresActiveMatch: true)
        }

        session.onOverloadMatchStarted = { [weak self] payload in
            guard let self else { return }
            self.overloadViewModel.attachAsMultiplayerClient(payload)
            self.presentGameSafely(.overload, requiresActiveMatch: true)
        }

        session.onStarSnatchMatchStarted = { [weak self] payload in
            guard let self else { return }
            self.starSnatchViewModel.attachAsMultiplayerClient(payload)
            self.presentGameSafely(.starSnatch, requiresActiveMatch: true)
        }

        session.onBrainMatchStarted = { [weak self] payload in
            guard let self, payload.gameId.isBrainTraining else { return }
            self.brainSession.attachAsMultiplayerClient(payload)
            self.presentGameSafely(payload.gameId, requiresActiveMatch: true)
        }

        session.onReturnToLobby = { [weak self] _ in
            guard let self else { return }
            self.pendingPresentationTask?.cancel()
            self.pendingPresentationTask = nil
            self.pendingGameToPresent = nil
            self.setupGame = nil
            self.cancelAllActiveMatches()
            self.activeGame = nil
            self.isTransitioningToMatch = false
            self.updateIdleTimer()
            self.reopenLobbyIfStillConnected()
        }
    }

    // MARK: - Scene Lifecycle

    public func handleScenePhase(_ phase: ScenePhase) {
        currentScenePhase = phase
        p2pSession.handleScenePhase(phase)

        if phase == .background {
            ArcadeFeedback.shared.pauseForBackground()
        }

        if let game = activeGame {
            switch game {
            case .wanted:
                wantedViewModel.handleScenePhase(phase)
            case .timber:
                timberViewModel.handleScenePhase(phase)
            case .colorDrop:
                colorDropViewModel.handleScenePhase(phase)
            case .mathletics:
                mathleticsViewModel.handleScenePhase(phase)
            case .overload:
                overloadViewModel.handleScenePhase(phase)
            case .starSnatch:
                starSnatchViewModel.handleScenePhase(phase)
            case .speedMatch, .memoryMatrix, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow, .echoPulse,
                 .lowToHigh, .headCount, .triangleMath, .connectMaze, .numberCruncher, .timeLapse:
                brainSession.handleScenePhase(phase)
            }
        }

        updateIdleTimer()
    }

    private func cancelAllActiveMatches() {
        wantedViewModel.cancelActiveMatch()
        timberViewModel.cancelActiveMatch()
        colorDropViewModel.cancelActiveMatch()
        mathleticsViewModel.cancelActiveMatch()
        overloadViewModel.cancelActiveMatch()
        starSnatchViewModel.cancelActiveMatch()
        brainSession.cancelActiveMatch()
    }

    private func updateIdleTimer() {
        #if canImport(UIKit)
        let keepAwake = !ArcadeTheme.isUITestQuiesce
            && currentScenePhase == .active
            && (activeGame != nil || p2pSession.role == .host)
        UIApplication.shared.isIdleTimerDisabled = keepAwake
        #endif
    }

    // MARK: - Entry Points: Create a Room, Join a Room, Play Solo

    public func openCreateRoom(defaultGame: MinigameID? = nil) {
        pendingReopenLobbyTask?.cancel()
        pendingReopenLobbyTask = nil
        pendingPresentationTask?.cancel()
        pendingPresentationTask = nil
        pendingGameToPresent = nil
        pendingLobbyGameAfterSetup = nil
        setupGame = nil
        isTransitioningToMatch = false
        if let defaultGame {
            p2pSession.selectedGame = defaultGame
        }
        lobbyEntryMode = .createRoom
        if p2pSession.role == .host && p2pSession.phase == .inMatch && activeGame == nil {
            p2pSession.markMatchPhase(false)
        } else if p2pSession.role != .host || p2pSession.phase == .idle {
            p2pSession.hostRoom()
        }
        isShowingLobby = true
        updateIdleTimer()
    }

    public func openJoinRoom() {
        pendingReopenLobbyTask?.cancel()
        pendingReopenLobbyTask = nil
        pendingPresentationTask?.cancel()
        pendingPresentationTask = nil
        pendingGameToPresent = nil
        pendingLobbyGameAfterSetup = nil
        setupGame = nil
        isTransitioningToMatch = false
        lobbyEntryMode = .joinRoom
        if p2pSession.role != .client || p2pSession.phase == .idle {
            p2pSession.startBrowsing()
        }
        isShowingLobby = true
        updateIdleTimer()
    }

    /// Switches seamlessly between hosting your own lobby and joining a friend's lobby
    /// without dismissing the lobby sheet.
    public func switchLobbyMode(to mode: LobbyEntryMode) {
        pendingReopenLobbyTask?.cancel()
        pendingReopenLobbyTask = nil
        lobbyEntryMode = mode
        switch mode {
        case .createRoom:
            if p2pSession.role != .host || p2pSession.phase == .idle {
                p2pSession.hostRoom()
            } else if p2pSession.phase == .inMatch && activeGame == nil {
                p2pSession.markMatchPhase(false)
            }
        case .joinRoom:
            if p2pSession.role != .client || p2pSession.phase == .idle {
                p2pSession.startBrowsing()
            }
        }
        updateIdleTimer()
    }

    public func openActiveRoom() {
        pendingReopenLobbyTask?.cancel()
        pendingReopenLobbyTask = nil
        if p2pSession.role == .host {
            lobbyEntryMode = .createRoom
            if p2pSession.phase == .inMatch && activeGame == nil {
                p2pSession.markMatchPhase(false)
            }
        } else if p2pSession.role == .client {
            lobbyEntryMode = .joinRoom
        }
        isShowingLobby = true
        updateIdleTimer()
    }

    public func openLobby(for game: MinigameID) {
        openCreateRoom(defaultGame: game)
    }

    /// Presents the pre-game difficulty & time/lives setup sheet for any of the 18 games.
    public func openGameSetup(for game: MinigameID) {
        pendingReopenLobbyTask?.cancel()
        pendingReopenLobbyTask = nil
        pendingPresentationTask?.cancel()
        pendingPresentationTask = nil
        pendingGameToPresent = nil
        pendingLobbyGameAfterSetup = nil
        isTransitioningToMatch = false
        setupGame = game
    }

    /// Transitions cleanly from the pre-game setup sheet into creating a multiplayer lobby for `game`,
    /// waiting for SwiftUI's `onDismiss` (with a 750ms fallback guard) so UIKit never drops the sheet.
    public func transitionSetupToCreateRoom(for game: MinigameID) {
        pendingPresentationTask?.cancel()
        pendingPresentationTask = nil
        pendingGameToPresent = nil
        pendingReopenLobbyTask?.cancel()
        pendingReopenLobbyTask = nil

        if setupGame != nil {
            pendingLobbyGameAfterSetup = game
            setupGame = nil
            pendingReopenLobbyTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 750_000_000)
                guard let self, !Task.isCancelled else { return }
                self.commitPendingLobbyFromSetupIfNeeded()
            }
        } else {
            openCreateRoom(defaultGame: game)
        }
    }

    private func commitPendingLobbyFromSetupIfNeeded() {
        pendingReopenLobbyTask = nil
        guard let targetGame = pendingLobbyGameAfterSetup else { return }
        pendingLobbyGameAfterSetup = nil
        openCreateRoom(defaultGame: targetGame)
    }

    // MARK: - Persisted Per-Game Solo Setup Configs

    private func setupStorageKey(for game: MinigameID) -> String {
        "minigames.soloSetup.v1.\(game.rawValue)"
    }

    private func loadSavedConfig<T: Decodable>(_ type: T.Type, for game: MinigameID) -> T? {
        guard !ArcadeTheme.isUITestQuiesce,
              let data = UserDefaults.standard.data(forKey: setupStorageKey(for: game)) else {
            return nil
        }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func saveConfig<T: Encodable>(_ value: T, for game: MinigameID) {
        guard !ArcadeTheme.isUITestQuiesce,
              let data = try? JSONEncoder().encode(value) else {
            return
        }
        UserDefaults.standard.set(data, forKey: setupStorageKey(for: game))
    }

    public func savedSoloWantedConfig() -> WantedMatchConfig {
        loadSavedConfig(WantedMatchConfig.self, for: .wanted) ?? .standard
    }

    public func savedSoloTimberConfig() -> TimberMatchConfig {
        loadSavedConfig(TimberMatchConfig.self, for: .timber) ?? .standard
    }

    public func savedSoloColorDropConfig() -> ColorDropMatchConfig {
        loadSavedConfig(ColorDropMatchConfig.self, for: .colorDrop) ?? .standard
    }

    public func savedSoloMathleticsConfig() -> MathleticsConfig {
        loadSavedConfig(MathleticsConfig.self, for: .mathletics) ?? .standard
    }

    public func savedSoloOverloadConfig() -> OverloadConfig {
        loadSavedConfig(OverloadConfig.self, for: .overload) ?? .standard
    }

    public func savedSoloStarSnatchConfig() -> StarSnatchConfig {
        loadSavedConfig(StarSnatchConfig.self, for: .starSnatch) ?? .standard
    }

    public func savedSoloBrainConfig(for gameId: MinigameID) -> BrainMatchConfig {
        if let saved = loadSavedConfig(BrainMatchConfig.self, for: gameId) {
            return saved
        }
        return brainSession.preferredSoloConfig(for: gameId, base: .standard)
    }

    public func launchSoloWanted(config: WantedMatchConfig? = nil) {
        let resolved = config ?? savedSoloWantedConfig()
        if let config {
            saveConfig(config, for: .wanted)
        }
        p2pSession.disconnect()
        wantedViewModel.startSoloArcade(config: resolved)
        presentGameSafely(.wanted)
    }

    public func launchSoloTimber(config: TimberMatchConfig? = nil) {
        let resolved = config ?? savedSoloTimberConfig()
        if let config {
            saveConfig(config, for: .timber)
        }
        p2pSession.disconnect()
        timberViewModel.startSoloSprint(config: resolved)
        presentGameSafely(.timber)
    }

    public func launchSoloColorDrop(config: ColorDropMatchConfig? = nil) {
        let resolved = config ?? savedSoloColorDropConfig()
        if let config {
            saveConfig(config, for: .colorDrop)
        }
        p2pSession.disconnect()
        colorDropViewModel.startSolo(config: resolved)
        presentGameSafely(.colorDrop)
    }

    public func launchSoloMathletics(config: MathleticsConfig? = nil) {
        let resolved = config ?? savedSoloMathleticsConfig()
        if let config {
            saveConfig(config, for: .mathletics)
        }
        p2pSession.disconnect()
        mathleticsViewModel.startSolo(config: resolved)
        presentGameSafely(.mathletics)
    }

    public func launchSoloOverload(config: OverloadConfig? = nil) {
        let resolved = config ?? savedSoloOverloadConfig()
        if let config {
            saveConfig(config, for: .overload)
        }
        p2pSession.disconnect()
        overloadViewModel.startSolo(config: resolved)
        presentGameSafely(.overload)
    }

    public func launchSoloStarSnatch(config: StarSnatchConfig? = nil) {
        let resolved = config ?? savedSoloStarSnatchConfig()
        if let config {
            saveConfig(config, for: .starSnatch)
        }
        p2pSession.disconnect()
        starSnatchViewModel.startSolo(config: resolved)
        presentGameSafely(.starSnatch)
    }

    public func launchSoloBrainGame(_ gameId: MinigameID, config: BrainMatchConfig? = nil) {
        guard gameId.isBrainTraining else { return }
        p2pSession.disconnect()
        let resolvedConfig: BrainMatchConfig
        if let config {
            saveConfig(config, for: gameId)
            if !ArcadeTheme.isUITestQuiesce {
                brainSession.saveSoloModePreference(
                    useLives: config.resolvedUsesLives(for: gameId),
                    for: gameId
                )
            }
            resolvedConfig = config
        } else {
            resolvedConfig = savedSoloBrainConfig(for: gameId)
        }
        brainSession.startSolo(gameId: gameId, config: resolvedConfig)
        presentGameSafely(gameId)
    }

    public func launchHostMultiplayerGame() {
        switch p2pSession.selectedGame {
        case .wanted:
            wantedViewModel.startMultiplayerAsHost()
            presentGameSafely(.wanted, requiresActiveMatch: true)
        case .timber:
            timberViewModel.startMultiplayerAsHost()
            presentGameSafely(.timber, requiresActiveMatch: true)
        case .colorDrop:
            colorDropViewModel.startMultiplayerAsHost()
            presentGameSafely(.colorDrop, requiresActiveMatch: true)
        case .mathletics:
            mathleticsViewModel.startMultiplayerAsHost()
            presentGameSafely(.mathletics, requiresActiveMatch: true)
        case .overload:
            overloadViewModel.startMultiplayerAsHost()
            presentGameSafely(.overload, requiresActiveMatch: true)
        case .starSnatch:
            starSnatchViewModel.startMultiplayerAsHost()
            presentGameSafely(.starSnatch, requiresActiveMatch: true)
        case .speedMatch, .memoryMatrix, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow, .echoPulse,
             .lowToHigh, .headCount, .triangleMath, .connectMaze, .numberCruncher, .timeLapse:
            let selected = p2pSession.selectedGame
            brainSession.startMultiplayerAsHost(gameId: selected)
            presentGameSafely(selected, requiresActiveMatch: true)
        }
    }

    public func handleSetupSheetDismissed() {
        if pendingGameToPresent != nil {
            // UIKit has finished tearing down the pre-game setup sheet; yield one brief slice
            // before presenting the full-screen cover so UIKit never drops or collides the cover.
            pendingPresentationTask?.cancel()
            pendingPresentationTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 60_000_000)
                guard let self, !Task.isCancelled else { return }
                self.commitPendingGamePresentationIfNeeded()
            }
            updateIdleTimer()
            return
        }
        if pendingLobbyGameAfterSetup != nil {
            pendingReopenLobbyTask?.cancel()
            pendingReopenLobbyTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 60_000_000)
                guard let self, !Task.isCancelled else { return }
                self.commitPendingLobbyFromSetupIfNeeded()
            }
            updateIdleTimer()
            return
        }
        updateIdleTimer()
    }

    public func handleLobbySheetDismissed() {
        if pendingGameToPresent != nil {
            // UIKit has finished tearing down the Lobby sheet; yield one brief runloop slice
            // before presenting the full-screen cover so UIKit never drops or collides the cover.
            pendingPresentationTask?.cancel()
            pendingPresentationTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 60_000_000)
                guard let self, !Task.isCancelled else { return }
                self.commitPendingGamePresentationIfNeeded()
            }
            updateIdleTimer()
            return
        }
        if !isTransitioningToMatch && activeGame == nil && p2pSession.phase != .inMatch {
            p2pSession.disconnect()
        }
        updateIdleTimer()
    }

    /// Invoked by SwiftUI's `.fullScreenCover(..., onDismiss:)` only after the cover has genuinely
    /// finished dismissing — guarantees match tasks are cleaned up without spurious view-diff cancels.
    public func handleGameCoverDismissed() {
        guard activeGame == nil, !isTransitioningToMatch, pendingGameToPresent == nil else { return }
        cancelAllActiveMatches()
        updateIdleTimer()
    }

    public func dismissGame() {
        pendingPresentationTask?.cancel()
        pendingPresentationTask = nil
        pendingGameToPresent = nil
        let shouldReturnToRoom = (p2pSession.role != .idle && p2pSession.phase == .inLobby)
        activeGame = nil
        isTransitioningToMatch = false
        updateIdleTimer()
        if shouldReturnToRoom {
            reopenLobbyIfStillConnected()
        }
    }

    private func reopenLobbyIfStillConnected() {
        guard p2pSession.role != .idle && p2pSession.phase == .inLobby else { return }
        lobbyEntryMode = (p2pSession.role == .host) ? .createRoom : .joinRoom
        pendingReopenLobbyTask?.cancel()
        pendingReopenLobbyTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 360_000_000)
            guard let self, !Task.isCancelled else { return }
            self.pendingReopenLobbyTask = nil
            guard self.activeGame == nil, self.p2pSession.phase == .inLobby else { return }
            self.isShowingLobby = true
            self.updateIdleTimer()
        }
    }

    private func presentGameSafely(_ game: MinigameID, requiresActiveMatch: Bool = false) {
        pendingPresentationTask?.cancel()
        pendingPresentationTask = nil
        pendingReopenLobbyTask?.cancel()
        pendingReopenLobbyTask = nil
        pendingLobbyGameAfterSetup = nil

        if activeGame == game {
            pendingGameToPresent = nil
            isTransitioningToMatch = false
            updateIdleTimer()
            return
        }
        if isShowingLobby || setupGame != nil {
            isTransitioningToMatch = true
            pendingGameToPresent = (game: game, requiresActiveMatch: requiresActiveMatch)
            isShowingLobby = false
            setupGame = nil
            // Fallback guard if `onDismiss` never arrives (e.g. headless test or interrupted sheet).
            pendingPresentationTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 750_000_000)
                guard let self, !Task.isCancelled else { return }
                self.commitPendingGamePresentationIfNeeded()
            }
        } else {
            pendingGameToPresent = nil
            isTransitioningToMatch = false
            activeGame = game
            updateIdleTimer()
        }
    }

    private func commitPendingGamePresentationIfNeeded() {
        pendingPresentationTask = nil
        guard let pending = pendingGameToPresent else {
            isTransitioningToMatch = false
            updateIdleTimer()
            return
        }
        pendingGameToPresent = nil
        isTransitioningToMatch = false
        if pending.requiresActiveMatch && p2pSession.phase != .inMatch {
            cancelAllActiveMatches()
            updateIdleTimer()
            return
        }
        activeGame = pending.game
        updateIdleTimer()
    }
}

import Foundation
@preconcurrency import MultipeerConnectivity
import UIKit

public enum SessionRole: Equatable, Sendable {
    case idle
    case host
    case client
}

public enum SessionConnectionPhase: Equatable, Sendable {
    case idle
    case browsing
    case connecting
    case inLobby
    case inMatch
}

/// Low-latency Peer-to-Peer multiplayer transport over Apple MultipeerConnectivity
/// (direct AWDL Wi-Fi / LAN / Bluetooth discovery) with NTP clock sync,
/// content-addressed custom face syncing, and actor-serialized packet handling.
@MainActor
public final class P2PMultiplayerSession: ObservableObject {
    public static let serviceType = "miniparty-p2p"
    public static let maxPlayers = 8

    // MARK: - Published Lobby & Connection State

    @Published public private(set) var role: SessionRole = .idle
    @Published public private(set) var phase: SessionConnectionPhase = .idle
    @Published public private(set) var roomCode: String = ""
    @Published public private(set) var players: [PlayerProfile] = []
    @Published public private(set) var syncedPlayerIds: Set<String> = []
    @Published public private(set) var nearbyRooms: [NearbyRoom] = []
    @Published public var selectedGame: MinigameID = .wanted {
        didSet {
            if role == .host && phase == .inLobby {
                startAdvertising()
                broadcastLobbySnapshot()
            }
        }
    }
    @Published public var matchConfig: WantedMatchConfig = .standard {
        didSet {
            if role == .host && phase == .inLobby {
                broadcastLobbySnapshot()
            }
        }
    }
    @Published public var timberConfig: TimberMatchConfig = .standard {
        didSet {
            if role == .host && phase == .inLobby {
                broadcastLobbySnapshot()
            }
        }
    }
    @Published public var mathleticsConfig: MathleticsConfig = .standard {
        didSet {
            if role == .host && phase == .inLobby {
                broadcastLobbySnapshot()
            }
        }
    }
    @Published public private(set) var clockSyncState: ClockSyncState = .unsynced
    @Published public private(set) var statusBanner: String?
    @Published public private(set) var errorMessage: String?

    // MARK: - Local Identity

    public let localPlayerId: String
    @Published public var localDisplayName: String {
        didSet {
            UserDefaults.standard.set(localDisplayName, forKey: "minigames.displayName")
            syncLocalProfileChangeIfInLobby()
        }
    }
    @Published public var localBadgeEmoji: String {
        didSet {
            UserDefaults.standard.set(localBadgeEmoji, forKey: "minigames.badgeEmoji")
            syncLocalProfileChangeIfInLobby()
        }
    }
    @Published public var localCharacter: PlayableCharacter {
        didSet {
            UserDefaults.standard.set(localCharacter.rawValue, forKey: "minigames.selectedCharacter")
            syncLocalProfileChangeIfInLobby()
        }
    }

    // MARK: - Match Event Callbacks (consumed by Active Minigame ViewModel)

    public var onMatchStarted: ((UInt64, WantedMatchConfig, [FaceAsset], [PlayerMatchStats]) -> Void)?
    public var onRoundStarted: ((RoundDescriptor) -> Void)?
    public var onTapClaimReceived: ((TapClaimPayload, String) -> Void)?
    public var onWrongTapNotice: ((UInt64, Int, String, [PlayerMatchStats]) -> Void)?
    public var onRoundResolved: ((RoundResolutionPayload) -> Void)?
    public var onMatchFinished: ((UInt64, [PlayerMatchStats]) -> Void)?
    public var onTimberMatchStarted: ((TimberMatchStartPayload) -> Void)?
    public var onTimberProgressReceived: ((TimberProgressPayload, String) -> Void)?
    public var onTimberStandingsSync: ((UInt64, [TimberPlayerProgress]) -> Void)?
    public var onTimberMatchFinished: ((UInt64, [TimberPlayerProgress]) -> Void)?
    public var onMathleticsMatchStarted: ((MathleticsMatchStartPayload) -> Void)?
    public var onMathleticsProgressReceived: ((MathleticsProgressPayload, String) -> Void)?
    public var onMathleticsStandingsSync: ((UInt64, [MathleticsPlayerProgress]) -> Void)?
    public var onMathleticsMatchFinished: ((UInt64, [MathleticsPlayerProgress]) -> Void)?
    public var onPartyMatchStarted: ((PartyMatchStartPayload) -> Void)?
    public var onPartyTelemetryReceived: ((PartyPlayerTelemetry, String) -> Void)?
    public var onSnowballInputReceived: ((SnowballInputPayload, String) -> Void)?
    public var onSnowballWorldSnapshot: ((SnowballWorldSnapshot) -> Void)?
    public var onBooksquirmInputReceived: ((BooksquirmInputPayload, String) -> Void)?
    public var onBooksquirmWorldSnapshot: ((BooksquirmWorldSnapshot) -> Void)?
    public var onHotRopeJumpActionReceived: ((HotRopeJumpActionPayload, String) -> Void)?
    public var onHotRopeWorldSnapshot: ((HotRopeWorldSnapshot) -> Void)?
    public var onPartyPlayerEliminated: ((UInt64, String, Int, Int) -> Void)?
    public var onPartyStandingsSync: ((UInt64, [PartyPlayerStanding]) -> Void)?
    public var onPartyMatchFinished: ((UInt64, [PartyPlayerStanding]) -> Void)?
    public var onReturnToLobby: ((UInt64) -> Void)?
    public var onPlayerDisconnectedDuringMatch: ((String) -> Void)?
    public var onHostDisconnected: (() -> Void)?

    /// Optional in-memory transport hook used by end-to-end automated multiplayer tests
    /// to deliver real JSON-encoded `WireMessage` packets across Host and Client sessions.
    public var loopbackSendHook: ((_ data: Data, _ toHostOnly: Bool, _ targetPlayerId: String?, _ reliable: Bool) -> Void)?

    // MARK: - Clock Synchronizer

    public let clockSync = ClockSynchronizer()

    // MARK: - Private Transport Plumbing

    private weak var faceStore: FaceStore?
    private var localPeerID: MCPeerID!
    private var mcSession: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var delegateProxy: MultipeerDelegateProxy?

    private var discoveredPeersByRoomId: [String: (peer: MCPeerID, room: NearbyRoom)] = [:]
    private var peerToPlayerId: [MCPeerID: String] = [:]
    private var playerIdToPeer: [String: MCPeerID] = [:]
    private var hostPeer: MCPeerID?

    private var pingLoopTask: Task<Void, Never>?
    private var pingSeq: UInt32 = 0
    private var pendingAutoJoinCode: String?
    private var currentDeckSignature: String = ""
    private var lastAdvertisedInfo: [String: String]?

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(
        faceStore: FaceStore,
        customPlayerId: String? = nil,
        customDisplayName: String? = nil,
        customCharacter: PlayableCharacter? = nil
    ) {
        self.faceStore = faceStore

        if let customPlayerId {
            self.localPlayerId = customPlayerId
        } else if let savedId = UserDefaults.standard.string(forKey: "minigames.localPlayerId"), !savedId.isEmpty {
            self.localPlayerId = savedId
        } else {
            let newId = UUID().uuidString
            UserDefaults.standard.set(newId, forKey: "minigames.localPlayerId")
            self.localPlayerId = newId
        }

        let defaultName = UIDevice.current.name
            .replacingOccurrences(of: "'s iPhone", with: "")
            .replacingOccurrences(of: "'s iPad", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.localDisplayName = customDisplayName
            ?? UserDefaults.standard.string(forKey: "minigames.displayName")
            ?? (defaultName.isEmpty ? "Player" : String(defaultName.prefix(16)))
        self.localBadgeEmoji = UserDefaults.standard.string(forKey: "minigames.badgeEmoji") ?? "⚡️"
        let savedCharRaw = UserDefaults.standard.string(forKey: "minigames.selectedCharacter") ?? PlayableCharacter.mario.rawValue
        self.localCharacter = customCharacter ?? (PlayableCharacter(rawValue: savedCharRaw) ?? .mario)

        rebuildLocalPeerIdentity()
    }

    private func syncLocalProfileChangeIfInLobby() {
        if role == .host && phase == .inLobby {
            if let idx = players.firstIndex(where: { $0.id == localPlayerId }) {
                players[idx].displayName = localDisplayName
                players[idx].badgeEmoji = localBadgeEmoji
                players[idx].character = localCharacter
                broadcastLobbySnapshot()
            }
        } else if role == .client && phase == .inLobby {
            sendToHost(.hello(profile: localProfile), reliable: true)
        }
    }

    public var localProfile: PlayerProfile {
        PlayerProfile(
            id: localPlayerId,
            displayName: localDisplayName,
            badgeEmoji: localBadgeEmoji,
            character: localCharacter,
            isHost: role == .host,
            isReady: true,
            pingMs: role == .host ? 0 : (clockSyncState.isSynced ? clockSyncState.bestRttMs : nil)
        )
    }

    // MARK: - Host & Join Lifecycle

    public func hostRoom(config: WantedMatchConfig = .standard) {
        disconnect()
        rebuildLocalPeerIdentity()
        self.matchConfig = config
        self.role = .host
        self.phase = .inLobby
        self.roomCode = Self.generateRoomCode()
        self.errorMessage = nil
        self.statusBanner = "Room \(roomCode) is live on local Wi-Fi"

        let hostProfile = localProfile
        self.players = [hostProfile]
        self.syncedPlayerIds = [localPlayerId]
        self.currentDeckSignature = deckSignature(for: faceStore?.activeLocalDeck ?? [])

        let proxy = makeDelegateProxy()
        let session = MCSession(peer: localPeerID, securityIdentity: nil, encryptionPreference: .none)
        session.delegate = proxy
        self.mcSession = session

        startAdvertising()
    }

    public func startBrowsing(autoJoinCode: String? = nil) {
        disconnect()
        rebuildLocalPeerIdentity()
        self.role = .client
        self.phase = .browsing
        self.pendingAutoJoinCode = autoJoinCode?.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        self.errorMessage = nil
        self.statusBanner = "Scanning nearby Wi-Fi & Bluetooth..."

        let proxy = makeDelegateProxy()
        let session = MCSession(peer: localPeerID, securityIdentity: nil, encryptionPreference: .none)
        session.delegate = proxy
        self.mcSession = session

        let browser = MCNearbyServiceBrowser(peer: localPeerID, serviceType: Self.serviceType)
        browser.delegate = proxy
        browser.startBrowsingForPeers()
        self.browser = browser
    }

    public func joinRoom(_ room: NearbyRoom) {
        guard let entry = discoveredPeersByRoomId[room.id],
              let session = mcSession,
              let browser = browser else {
            errorMessage = "That room is no longer nearby."
            return
        }
        phase = .connecting
        roomCode = room.roomCode
        statusBanner = "Connecting to \(room.hostName)..."
        errorMessage = nil
        browser.invitePeer(entry.peer, to: session, withContext: nil, timeout: 12)
    }

    public func tryJoinByCode(_ code: String) {
        let cleaned = code.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        if let match = nearbyRooms.first(where: { $0.roomCode == cleaned }) {
            joinRoom(match)
        } else {
            pendingAutoJoinCode = cleaned
            if phase != .browsing {
                startBrowsing(autoJoinCode: cleaned)
            } else {
                statusBanner = "Looking for room \(cleaned)..."
            }
        }
    }

    public func refreshHostDeckAndSync() {
        guard role == .host else { return }
        let newSig = deckSignature(for: faceStore?.activeLocalDeck ?? [])
        if newSig != currentDeckSignature {
            currentDeckSignature = newSig
            syncedPlayerIds = [localPlayerId]
        }
        broadcastLobbySnapshot()
    }

    public func markMatchPhase(_ inMatch: Bool) {
        guard role != .idle else { return }
        phase = inMatch ? .inMatch : .inLobby
        if role == .host {
            if inMatch {
                advertiser?.stopAdvertisingPeer()
                advertiser = nil
            } else {
                startAdvertising()
                broadcastLobbySnapshot()
            }
        }
    }

    public func disconnect() {
        pingLoopTask?.cancel()
        pingLoopTask = nil

        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        lastAdvertisedInfo = nil
        browser?.stopBrowsingForPeers()
        browser = nil
        mcSession?.disconnect()
        mcSession = nil
        delegateProxy = nil

        discoveredPeersByRoomId.removeAll()
        peerToPlayerId.removeAll()
        playerIdToPeer.removeAll()
        hostPeer = nil
        nearbyRooms.removeAll()
        players.removeAll()
        syncedPlayerIds.removeAll()
        pendingAutoJoinCode = nil
        roomCode = ""
        role = .idle
        phase = .idle
        statusBanner = nil
        clockSyncState = .unsynced
        faceStore?.clearRemoteSessionFaces()
        Task { await clockSync.reset() }
    }

    // MARK: - Loopback Test Harness Support

    public func configureForLoopbackHost(roomCode: String = "TEST", players: [PlayerProfile]) {
        self.role = .host
        self.phase = .inLobby
        self.roomCode = roomCode
        self.players = players
        self.syncedPlayerIds = Set(players.map(\.id))
        self.currentDeckSignature = deckSignature(for: faceStore?.activeLocalDeck ?? [])
    }

    public func configureForLoopbackClient(roomCode: String = "TEST", players: [PlayerProfile]) {
        self.role = .client
        self.phase = .inLobby
        self.roomCode = roomCode
        self.players = players
        self.syncedPlayerIds = Set(players.map(\.id))
    }

    public func receiveLoopbackData(_ data: Data, fromPlayerId: String, receivedAtMs: Int64 = MonotonicClock.nowMs()) {
        processIncomingData(data, fromPeer: nil, overrideSenderId: fromPlayerId, receivedAtMs: receivedAtMs)
    }

    // MARK: - Outgoing Message Helpers

    public func broadcast(_ message: WireMessage, reliable: Bool = true) {
        if let hook = loopbackSendHook {
            if let data = try? encoder.encode(message) {
                hook(data, false, nil, reliable)
            }
            return
        }
        guard let session = mcSession, !session.connectedPeers.isEmpty else { return }
        send(message, to: session.connectedPeers, reliable: reliable)
    }

    public func sendToHost(_ message: WireMessage, reliable: Bool = true) {
        if let hook = loopbackSendHook {
            if let data = try? encoder.encode(message) {
                hook(data, true, nil, reliable)
            }
            return
        }
        guard let hostPeer else { return }
        send(message, to: [hostPeer], reliable: reliable)
    }

    public func sendToPlayer(_ playerId: String, message: WireMessage, reliable: Bool = true) {
        if let hook = loopbackSendHook {
            if let data = try? encoder.encode(message) {
                hook(data, false, playerId, reliable)
            }
            return
        }
        guard let peer = playerIdToPeer[playerId] else { return }
        send(message, to: [peer], reliable: reliable)
    }

    private func send(_ message: WireMessage, to peers: [MCPeerID], reliable: Bool) {
        guard let session = mcSession, !peers.isEmpty else { return }
        do {
            let data = try encoder.encode(message)
            try session.send(data, toPeers: peers, with: reliable ? .reliable : .unreliable)
        } catch {
            // Transient send error on disconnected peer is handled via peerState callback
        }
    }

    private func sendReply(_ message: WireMessage, toPeer peer: MCPeerID?, fallbackPlayerId: String?, reliable: Bool) {
        if let peer {
            send(message, to: [peer], reliable: reliable)
        } else if let fallbackPlayerId {
            sendToPlayer(fallbackPlayerId, message: message, reliable: reliable)
        }
    }

    // MARK: - Host Snapshot & Advertising

    private func startAdvertising() {
        guard role == .host, let proxy = delegateProxy else { return }
        let info: [String: String] = [
            "code": roomCode,
            "host": String(localDisplayName.prefix(16)),
            "game": selectedGame.rawValue,
            "players": "\(players.count)"
        ]
        // Avoid tearing down and restarting Bonjour advertising when discovery info is unchanged
        if advertiser != nil && lastAdvertisedInfo == info {
            return
        }
        advertiser?.stopAdvertisingPeer()
        lastAdvertisedInfo = info
        let adv = MCNearbyServiceAdvertiser(
            peer: localPeerID,
            discoveryInfo: info,
            serviceType: Self.serviceType
        )
        adv.delegate = proxy
        adv.startAdvertisingPeer()
        self.advertiser = adv
    }

    private func broadcastLobbySnapshot() {
        guard role == .host else { return }
        let deck = faceStore?.activeLocalDeck ?? []
        let snapshot = WireMessage.lobbySnapshot(
            roomCode: roomCode,
            selectedGame: selectedGame,
            config: matchConfig,
            timberConfig: timberConfig,
            mathleticsConfig: mathleticsConfig,
            players: players,
            deckManifest: deck,
            syncedPlayerIds: Array(syncedPlayerIds)
        )
        broadcast(snapshot, reliable: true)
    }

    private func startClientClockSyncLoop() {
        pingLoopTask?.cancel()
        pingLoopTask = Task { [weak self] in
            // Fast 5-sample initial lock-in (~500ms total) for ~1-2ms offset precision
            for _ in 0..<5 {
                guard !Task.isCancelled else { return }
                self?.sendClockPing()
                try? await Task.sleep(nanoseconds: 110_000_000)
            }
            // Gentle keep-alive every 3 seconds
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { return }
                self?.sendClockPing()
            }
        }
    }

    private func sendClockPing() {
        guard role == .client, hostPeer != nil else { return }
        pingSeq &+= 1
        let now = MonotonicClock.nowMs()
        sendToHost(.clockPing(seq: pingSeq, clientSendMs: now), reliable: true)
    }

    // MARK: - Incoming Delegate Events (MainActor serialized)

    fileprivate func handlePeerStateChange(peer: MCPeerID, state: MCSessionState) {
        switch state {
        case .connected:
            if role == .client {
                hostPeer = peer
                phase = .inLobby
                browser?.stopBrowsingForPeers()
                statusBanner = "Connected to room \(roomCode)"
                sendToHost(.hello(profile: localProfile), reliable: true)
                startClientClockSyncLoop()
            } else if role == .host {
                broadcastLobbySnapshot()
            }

        case .notConnected:
            if role == .client && peer == hostPeer {
                let wasInMatch = (phase == .inMatch)
                errorMessage = "Host disconnected from the room."
                disconnect()
                if wasInMatch {
                    onHostDisconnected?()
                }
            } else if role == .host {
                if let removedPlayerId = peerToPlayerId.removeValue(forKey: peer) {
                    playerIdToPeer.removeValue(forKey: removedPlayerId)
                    players.removeAll { $0.id == removedPlayerId }
                    syncedPlayerIds.remove(removedPlayerId)
                    if phase == .inMatch {
                        onPlayerDisconnectedDuringMatch?(removedPlayerId)
                    } else {
                        startAdvertising()
                        broadcastLobbySnapshot()
                    }
                }
            }

        case .connecting:
            break
        @unknown default:
            break
        }
    }

    fileprivate func handleIncomingData(_ data: Data, from peer: MCPeerID, receivedAtMs: Int64) {
        processIncomingData(data, fromPeer: peer, overrideSenderId: nil, receivedAtMs: receivedAtMs)
    }

    private func processIncomingData(
        _ data: Data,
        fromPeer peer: MCPeerID?,
        overrideSenderId: String?,
        receivedAtMs: Int64
    ) {
        guard let message = try? decoder.decode(WireMessage.self, from: data) else { return }

        func resolvedSenderId(fallback: String) -> String {
            if let overrideSenderId { return overrideSenderId }
            if let peer, let mapped = peerToPlayerId[peer] { return mapped }
            return fallback
        }

        switch message {
        case .hello(let profile):
            guard role == .host else { return }
            if let peer {
                peerToPlayerId[peer] = profile.id
                playerIdToPeer[profile.id] = peer
            }
            var cleanProfile = profile
            cleanProfile.isHost = false
            if let idx = players.firstIndex(where: { $0.id == profile.id }) {
                players[idx] = cleanProfile
            } else {
                players.append(cleanProfile)
            }
            startAdvertising()
            broadcastLobbySnapshot()

        case .lobbySnapshot(let code, let game, let config, let tConfig, let mConfig, let roster, let deckManifest, let syncedIds):
            guard role == .client else { return }
            self.roomCode = code
            self.selectedGame = game
            self.matchConfig = config
            self.timberConfig = tConfig
            self.mathleticsConfig = mConfig
            self.players = roster
            self.syncedPlayerIds = Set(syncedIds)
            handleClientDeckManifest(deckManifest)

        case .playerReady(let playerId, let isReady):
            guard role == .host else { return }
            if let idx = players.firstIndex(where: { $0.id == playerId }) {
                players[idx].isReady = isReady
                broadcastLobbySnapshot()
            }

        case .clockPing(let seq, let clientSendMs):
            guard role == .host else { return }
            let sendNow = MonotonicClock.nowMs()
            sendReply(
                .clockPong(seq: seq, clientSendMs: clientSendMs, hostRecvMs: receivedAtMs, hostSendMs: sendNow),
                toPeer: peer,
                fallbackPlayerId: overrideSenderId,
                reliable: true
            )

        case .clockPong(_, let clientSendMs, let hostRecvMs, let hostSendMs):
            guard role == .client else { return }
            Task { [weak self] in
                guard let self else { return }
                let updated = await self.clockSync.recordSample(
                    clientSendMs: clientSendMs,
                    hostRecvMs: hostRecvMs,
                    hostSendMs: hostSendMs,
                    clientRecvMs: receivedAtMs
                )
                self.clockSyncState = updated
            }

        case .requestMissingFaces(let requesterId, let hashes):
            guard role == .host, let faceStore else { return }
            let payloads = faceStore.makeTransferPayloads(for: Set(hashes))
            for payload in payloads {
                sendReply(.faceAssetChunk(payload: payload), toPeer: peer, fallbackPlayerId: overrideSenderId ?? requesterId, reliable: true)
            }

        case .faceAssetChunk(let payload):
            guard role == .client, let faceStore else { return }
            faceStore.ingestRemoteFacePayload(payload)
            checkAndSendClientFaceAck()

        case .faceSyncAck(let playerId, let signature):
            guard role == .host else { return }
            if signature == currentDeckSignature {
                syncedPlayerIds.insert(playerId)
                broadcastLobbySnapshot()
            }

        case .matchStarted(let epoch, let config, let deck, let standings):
            phase = .inMatch
            faceStore?.registerRemoteDeckManifest(deck)
            onMatchStarted?(epoch, config, deck, standings)

        case .roundStarted(let round):
            onRoundStarted?(round)

        case .tapClaim(let claim):
            guard role == .host else { return }
            let senderId = resolvedSenderId(fallback: claim.playerId)
            onTapClaimReceived?(claim, senderId)

        case .wrongTapNotice(let epoch, let roundIndex, let playerId, let standings):
            onWrongTapNotice?(epoch, roundIndex, playerId, standings)

        case .roundResolved(let resolution):
            onRoundResolved?(resolution)

        case .matchFinished(let epoch, let standings):
            onMatchFinished?(epoch, standings)

        case .timberMatchStarted(let payload):
            phase = .inMatch
            onTimberMatchStarted?(payload)

        case .timberProgress(let update):
            guard role == .host else { return }
            let senderId = resolvedSenderId(fallback: update.playerId)
            onTimberProgressReceived?(update, senderId)

        case .timberStandingsSync(let epoch, let standings):
            onTimberStandingsSync?(epoch, standings)

        case .timberMatchFinished(let epoch, let finalStandings):
            onTimberMatchFinished?(epoch, finalStandings)

        case .mathleticsMatchStarted(let payload):
            phase = .inMatch
            onMathleticsMatchStarted?(payload)

        case .mathleticsProgress(let update):
            guard role == .host else { return }
            let senderId = resolvedSenderId(fallback: update.playerId)
            onMathleticsProgressReceived?(update, senderId)

        case .mathleticsStandingsSync(let epoch, let standings):
            onMathleticsStandingsSync?(epoch, standings)

        case .mathleticsMatchFinished(let epoch, let finalStandings):
            onMathleticsMatchFinished?(epoch, finalStandings)

        case .partyMatchStarted(let payload):
            phase = .inMatch
            onPartyMatchStarted?(payload)

        case .partyTelemetry(let telemetry):
            let senderId = resolvedSenderId(fallback: telemetry.playerId)
            onPartyTelemetryReceived?(telemetry, senderId)

        case .snowballInput(let payload):
            guard role == .host else { return }
            let senderId = resolvedSenderId(fallback: payload.playerId)
            onSnowballInputReceived?(payload, senderId)

        case .snowballWorldSnapshot(let snapshot):
            guard role == .client else { return }
            onSnowballWorldSnapshot?(snapshot)

        case .booksquirmInput(let payload):
            guard role == .host else { return }
            let senderId = resolvedSenderId(fallback: payload.playerId)
            onBooksquirmInputReceived?(payload, senderId)

        case .booksquirmWorldSnapshot(let snapshot):
            guard role == .client else { return }
            onBooksquirmWorldSnapshot?(snapshot)

        case .hotRopeJumpAction(let payload):
            guard role == .host else { return }
            let senderId = resolvedSenderId(fallback: payload.playerId)
            onHotRopeJumpActionReceived?(payload, senderId)

        case .hotRopeWorldSnapshot(let snapshot):
            guard role == .client else { return }
            onHotRopeWorldSnapshot?(snapshot)

        case .partyPlayerEliminated(let epoch, let playerId, let survivedMs, let score):
            let senderId = (role == .host) ? resolvedSenderId(fallback: playerId) : playerId
            onPartyPlayerEliminated?(epoch, senderId, survivedMs, score)

        case .partyStandingsSync(let epoch, let standings):
            onPartyStandingsSync?(epoch, standings)

        case .partyMatchFinished(let epoch, let finalStandings):
            onPartyMatchFinished?(epoch, finalStandings)

        case .returnToLobby(let epoch):
            phase = .inLobby
            onReturnToLobby?(epoch)
        }
    }

    fileprivate func handleFoundPeer(peer: MCPeerID, info: [String: String]?) {
        guard role == .client else { return }
        let code = (info?["code"] ?? "LIVE").uppercased()
        let hostName = info?["host"] ?? peer.displayName
        let gameRaw = info?["game"] ?? MinigameID.wanted.rawValue
        let gameId = MinigameID(rawValue: gameRaw) ?? .wanted
        let count = Int(info?["players"] ?? "1") ?? 1

        let room = NearbyRoom(
            id: "\(peer.displayName)-\(code)",
            roomCode: code,
            hostName: hostName,
            gameId: gameId,
            playerCount: count
        )
        discoveredPeersByRoomId[room.id] = (peer, room)
        rebuildNearbyRoomsList()

        if let targetCode = pendingAutoJoinCode, targetCode == code, phase == .browsing {
            pendingAutoJoinCode = nil
            joinRoom(room)
        }
    }

    fileprivate func handleLostPeer(peer: MCPeerID) {
        discoveredPeersByRoomId = discoveredPeersByRoomId.filter { $0.value.peer != peer }
        rebuildNearbyRoomsList()
    }

    fileprivate func handleTransportError(_ message: String) {
        self.errorMessage = message
    }

    fileprivate func handleIncomingInvitation(
        from peer: MCPeerID,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        guard role == .host,
              phase == .inLobby,
              let session = mcSession,
              players.count < Self.maxPlayers else {
            invitationHandler(false, nil)
            return
        }
        invitationHandler(true, session)
    }

    // MARK: - Face Sync Helpers

    private var expectedRemoteDeck: [FaceAsset] = []

    private func handleClientDeckManifest(_ manifest: [FaceAsset]) {
        guard let faceStore else { return }
        expectedRemoteDeck = manifest
        faceStore.registerRemoteDeckManifest(manifest)
        let missing = manifest
            .map(\.contentHash)
            .filter { !faceStore.hasCachedImage(forHash: $0) }
        if missing.isEmpty {
            checkAndSendClientFaceAck()
        } else {
            sendToHost(.requestMissingFaces(playerId: localPlayerId, hashes: missing), reliable: true)
        }
    }

    private func checkAndSendClientFaceAck() {
        guard let faceStore, !expectedRemoteDeck.isEmpty else { return }
        let allPresent = expectedRemoteDeck.allSatisfy { faceStore.hasCachedImage(forHash: $0.contentHash) }
        if allPresent {
            let sig = deckSignature(for: expectedRemoteDeck)
            sendToHost(.faceSyncAck(playerId: localPlayerId, deckSignature: sig), reliable: true)
        }
    }

    private func deckSignature(for assets: [FaceAsset]) -> String {
        assets.map(\.contentHash).joined(separator: "|")
    }

    private func rebuildNearbyRoomsList() {
        nearbyRooms = discoveredPeersByRoomId.values
            .map(\.room)
            .sorted { $0.roomCode < $1.roomCode }
    }

    private func rebuildLocalPeerIdentity() {
        let suffix = String(localPlayerId.prefix(4))
        let safeName = String(localDisplayName.prefix(24))
        self.localPeerID = MCPeerID(displayName: "\(safeName)#\(suffix)")
    }

    private func makeDelegateProxy() -> MultipeerDelegateProxy {
        let proxy = MultipeerDelegateProxy(owner: self)
        self.delegateProxy = proxy
        return proxy
    }

    private static func generateRoomCode() -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<4).map { _ in chars.randomElement()! })
    }
}

// MARK: - Thread-Safe Delegate Bridge

private final class MultipeerDelegateProxy: NSObject,
    MCSessionDelegate,
    MCNearbyServiceAdvertiserDelegate,
    MCNearbyServiceBrowserDelegate {

    private weak var owner: P2PMultiplayerSession?

    init(owner: P2PMultiplayerSession) {
        self.owner = owner
    }

    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor [weak owner] in
            owner?.handlePeerStateChange(peer: peerID, state: state)
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        // Capture monotonic timestamp IMMEDIATELY on the MultipeerConnectivity receive thread
        // before hopping to MainActor so clock sync RTT has zero main-thread scheduling jitter!
        let recvMs = MonotonicClock.nowMs()
        Task { @MainActor [weak owner] in
            owner?.handleIncomingData(data, from: peerID, receivedAtMs: recvMs)
        }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}

    func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        Task { @MainActor [weak owner] in
            if let owner {
                owner.handleIncomingInvitation(from: peerID, invitationHandler: invitationHandler)
            } else {
                invitationHandler(false, nil)
            }
        }
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        let msg = "Could not host local room: \(error.localizedDescription)"
        Task { @MainActor [weak owner] in
            owner?.handleTransportError(msg)
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        Task { @MainActor [weak owner] in
            owner?.handleFoundPeer(peer: peerID, info: info)
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        Task { @MainActor [weak owner] in
            owner?.handleLostPeer(peer: peerID)
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        let msg = "Could not scan nearby rooms: \(error.localizedDescription)"
        Task { @MainActor [weak owner] in
            owner?.handleTransportError(msg)
        }
    }
}

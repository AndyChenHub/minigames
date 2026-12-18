import Foundation
@preconcurrency import MultipeerConnectivity
import SwiftUI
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
/// (direct AWDL Wi-Fi / LAN / Bluetooth discovery) with unreliable off-main-actor
/// NTP clock sync, content-addressed custom face syncing, serialized transport sends,
/// FIFO delegate bridging, and per-epoch monotonic snapshot filtering.
@MainActor
public final class P2PMultiplayerSession: ObservableObject {
    public static let serviceType = "miniparty-p2p"
    public static let maxPlayers = 8

    private static let peerIDArchiveDataKey = "minigames.archivedPeerID"
    private static let peerIDArchiveNameKey = "minigames.archivedPeerDisplayName"
    private static let maxPeerDisplayNamePrefixBytes = 58
    private static let pendingPingTTLMs: Int64 = 2_000
    private static let inFlightFaceTTLMs: Int64 = 8_000
    private static let pendingInviteTTLMs: Int64 = 15_000
    private static let maxRequestedFaceBatch = 32

    private struct InviteContext: Codable, Sendable {
        let roomCode: String
        let protocolVersion: String
    }

    private struct DiscoveredPeerEntry {
        let peer: MCPeerID
        let room: NearbyRoom
        let protocolVersion: String?
    }

    private enum StandingsStreamKind: Hashable {
        case timber
        case colorDrop
        case mathletics
        case brain(MinigameID)
    }

    // MARK: - Published Lobby & Connection State

    @Published public private(set) var role: SessionRole = .idle
    @Published public private(set) var phase: SessionConnectionPhase = .idle
    @Published public private(set) var roomCode: String = ""
    @Published public private(set) var players: [PlayerProfile] = []
    @Published public private(set) var syncedPlayerIds: Set<String> = []
    @Published public private(set) var nearbyRooms: [NearbyRoom] = []
    @Published public var selectedGame: MinigameID = .wanted {
        didSet {
            guard selectedGame != oldValue else { return }
            if role == .host && phase == .inLobby {
                scheduleDebouncedAdvertising()
                broadcastLobbySnapshot()
            }
        }
    }
    @Published public var matchConfig: WantedMatchConfig = .standard {
        didSet {
            guard matchConfig != oldValue else { return }
            if role == .host && phase == .inLobby {
                broadcastLobbySnapshot()
            }
        }
    }
    @Published public var timberConfig: TimberMatchConfig = .standard {
        didSet {
            guard timberConfig != oldValue else { return }
            if role == .host && phase == .inLobby {
                broadcastLobbySnapshot()
            }
        }
    }
    @Published public var colorDropConfig: ColorDropMatchConfig = .standard {
        didSet {
            guard colorDropConfig != oldValue else { return }
            if role == .host && phase == .inLobby {
                broadcastLobbySnapshot()
            }
        }
    }
    @Published public var mathleticsConfig: MathleticsConfig = .standard {
        didSet {
            guard mathleticsConfig != oldValue else { return }
            if role == .host && phase == .inLobby {
                broadcastLobbySnapshot()
            }
        }
    }
    @Published public var brainConfig: BrainMatchConfig = .standard {
        didSet {
            guard brainConfig != oldValue else { return }
            if role == .host && phase == .inLobby {
                broadcastLobbySnapshot()
            }
        }
    }
    @Published public var overloadConfig: OverloadConfig = .standard {
        didSet {
            guard overloadConfig != oldValue else { return }
            if role == .host && phase == .inLobby {
                broadcastLobbySnapshot()
            }
        }
    }
    @Published public var starSnatchConfig: StarSnatchConfig = .standard {
        didSet {
            guard starSnatchConfig != oldValue else { return }
            if role == .host && phase == .inLobby {
                broadcastLobbySnapshot()
            }
        }
    }
    @Published public private(set) var clockSyncState: ClockSyncState = .unsynced
    @Published public private(set) var statusBanner: String?
    @Published public private(set) var errorMessage: String?

    /// True once at least 3 clean round-trip clock sync samples have converged.
    public var isClockLocked: Bool {
        clockSyncState.isLocked
    }

    /// Peak reported best RTT among connected client peers (milliseconds), or `0` when unavailable.
    public var maxConnectedPeerRttMs: Int {
        players.filter { !$0.isHost }.compactMap(\.pingMs).max() ?? 0
    }

    // MARK: - Local Identity

    public let localPlayerId: String
    private let usesCustomIdentity: Bool

    @Published public var localDisplayName: String {
        didSet {
            guard localDisplayName != oldValue else { return }
            if !usesCustomIdentity {
                UserDefaults.standard.set(localDisplayName, forKey: "minigames.displayName")
            }
            scheduleDebouncedProfileSync()
        }
    }
    @Published public var localBadgeEmoji: String {
        didSet {
            guard localBadgeEmoji != oldValue else { return }
            if !usesCustomIdentity {
                UserDefaults.standard.set(localBadgeEmoji, forKey: "minigames.badgeEmoji")
            }
            syncLocalProfileChangeIfInLobby()
        }
    }
    @Published public var localCharacter: PlayableCharacter {
        didSet {
            guard localCharacter != oldValue else { return }
            if !usesCustomIdentity {
                UserDefaults.standard.set(localCharacter.rawValue, forKey: "minigames.selectedCharacter")
            }
            syncLocalProfileChangeIfInLobby()
        }
    }

    // MARK: - Match Event Callbacks (consumed by Active Minigame ViewModel)

    public var onMatchStarted: ((UInt64, WantedMatchConfig, [FaceAsset], [PlayerMatchStats], RoundDescriptor?) -> Void)?
    public var onRoundStarted: ((RoundDescriptor) -> Void)?
    public var onTapClaimReceived: ((TapClaimPayload, String) -> Void)?
    /// Invoked alongside `onTapClaimReceived` with `claim.playerId` already replaced by the
    /// transport-verified sender ID and `receivedAtMs` captured on the Multipeer receive thread.
    public var onTapClaimReceivedWithTimestamp: ((TapClaimPayload, Int64) -> Void)?
    public var onWrongTapNotice: ((UInt64, Int, String, [PlayerMatchStats]) -> Void)?
    public var onRoundResolved: ((RoundResolutionPayload) -> Void)?
    public var onMatchFinished: ((UInt64, [PlayerMatchStats]) -> Void)?

    public var onTimberMatchStarted: ((TimberMatchStartPayload) -> Void)?
    public var onTimberProgressReceived: ((TimberProgressPayload, String) -> Void)?
    public var onTimberStandingsSync: ((UInt64, [TimberPlayerProgress]) -> Void)?
    public var onTimberMatchFinished: ((UInt64, [TimberPlayerProgress]) -> Void)?

    public var onColorDropMatchStarted: ((ColorDropMatchStartPayload) -> Void)?
    public var onColorDropProgressReceived: ((ColorDropProgressPayload, String) -> Void)?
    public var onColorDropStandingsSync: ((UInt64, [ColorDropPlayerProgress]) -> Void)?
    public var onColorDropMatchFinished: ((UInt64, [ColorDropPlayerProgress]) -> Void)?

    public var onMathleticsMatchStarted: ((MathleticsMatchStartPayload) -> Void)?
    public var onMathleticsProgressReceived: ((MathleticsProgressPayload, String) -> Void)?
    public var onMathleticsStandingsSync: ((UInt64, [MathleticsPlayerProgress]) -> Void)?
    public var onMathleticsMatchFinished: ((UInt64, [MathleticsPlayerProgress]) -> Void)?

    public var onBrainMatchStarted: ((BrainMatchStartPayload) -> Void)?
    public var onBrainProgressReceived: ((BrainProgressPayload, String) -> Void)?
    public var onBrainStandingsSync: ((UInt64, MinigameID, [BrainPlayerProgress]) -> Void)?
    public var onBrainMatchFinished: ((UInt64, MinigameID, [BrainPlayerProgress]) -> Void)?

    public var onOverloadMatchStarted: ((OverloadMatchStartPayload) -> Void)?
    public var onOverloadControlActionReceived: ((OverloadActionPayload, String) -> Void)?
    public var onOverloadStateSync: ((OverloadStateSnapshot) -> Void)?
    public var onOverloadMatchFinished: ((UInt64, OverloadTeamSummary) -> Void)?

    public var onStarSnatchMatchStarted: ((SnatchMatchStartPayload) -> Void)?
    public var onStarSnatchRoundStarted: ((SnatchRoundDescriptor) -> Void)?
    public var onStarSnatchClaimReceived: ((SnatchClaimPayload, String, Int64) -> Void)?
    public var onStarSnatchFoulReceived: ((SnatchFoulPayload, String) -> Void)?
    public var onStarSnatchRoundResolved: ((SnatchRoundOutcome) -> Void)?
    public var onStarSnatchMatchFinished: ((UInt64, [SnatchPlayerScore]) -> Void)?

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
    private let sendQueue = DispatchQueue(label: "com.minigames.p2p.send", qos: .userInteractive)
    private let receiveQueue = DispatchQueue(label: "com.minigames.p2p.receive", qos: .userInteractive)
    private lazy var transportSender = SerialTransportSender(queue: sendQueue)
    private var localPeerID: MCPeerID!
    private var mcSession: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var delegateProxy: MultipeerDelegateProxy?

    private var discoveredPeersByKey: [String: DiscoveredPeerEntry] = [:]
    private var peerToPlayerId: [MCPeerID: String] = [:]
    private var playerIdToPeer: [String: MCPeerID] = [:]
    private var pendingInvitePeers: [MCPeerID: Int64] = [:]
    private var hostPeer: MCPeerID?
    private var invitingPeer: MCPeerID?

    private var pingLoopTask: Task<Void, Never>?
    private var advertiseDebounceTask: Task<Void, Never>?
    private var profileSyncDebounceTask: Task<Void, Never>?
    private var connectTimeoutTask: Task<Void, Never>?
    private var pingSeq: UInt32 = 0
    private var pendingPingSentMs: [UInt32: Int64] = [:]
    private var sessionGeneration: UInt64 = 0
    private var pendingAutoJoinCode: String?
    private var currentDeckSignature: String = ""
    private var expectedRemoteDeck: [FaceAsset] = []
    private var lastAckedDeckSignature: String?
    private var inFlightFaceHashes: [String: Int64] = [:]
    private var lastAdvertisedInfo: [String: String]?
    private var outgoingSnapshotSeqByKind: [StandingsStreamKind: (epoch: UInt64, seq: UInt32)] = [:]
    private var incomingSnapshotSeqByKind: [StandingsStreamKind: (epoch: UInt64, seq: UInt32)] = [:]
    private var isAppInBackground: Bool = false

    private let mainEncoder = JSONEncoder()
    private let mainDecoder = JSONDecoder()

    public init(
        faceStore: FaceStore,
        customPlayerId: String? = nil,
        customDisplayName: String? = nil,
        customCharacter: PlayableCharacter? = nil
    ) {
        self.faceStore = faceStore
        self.usesCustomIdentity = (customPlayerId != nil)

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

    private func scheduleDebouncedProfileSync() {
        profileSyncDebounceTask?.cancel()
        guard (role == .host || role == .client) && phase == .inLobby else { return }
        profileSyncDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.syncLocalProfileChangeIfInLobby()
        }
    }

    private func syncLocalProfileChangeIfInLobby() {
        profileSyncDebounceTask?.cancel()
        profileSyncDebounceTask = nil
        if role == .host && phase == .inLobby {
            if let idx = players.firstIndex(where: { $0.id == localPlayerId }) {
                players[idx].displayName = localDisplayName
                players[idx].badgeEmoji = localBadgeEmoji
                players[idx].character = localCharacter
                scheduleDebouncedAdvertising()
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

    // MARK: - App Scene Lifecycle

    public func handleScenePhase(_ scenePhase: ScenePhase) {
        switch scenePhase {
        case .background:
            isAppInBackground = true
            pingLoopTask?.cancel()
            pingLoopTask = nil
        case .active:
            guard isAppInBackground else { return }
            isAppInBackground = false
            if role == .host && phase == .inLobby {
                advertiser?.delegate = nil
                advertiser?.stopAdvertisingPeer()
                advertiser = nil
                lastAdvertisedInfo = nil
                startAdvertising()
            } else if role == .client && phase == .browsing, let proxy = delegateProxy {
                browser?.delegate = nil
                browser?.stopBrowsingForPeers()
                let refreshed = MCNearbyServiceBrowser(peer: localPeerID, serviceType: Self.serviceType)
                refreshed.delegate = proxy
                refreshed.startBrowsingForPeers()
                self.browser = refreshed
            } else if role == .client && (phase == .inLobby || phase == .inMatch) && hostPeer != nil {
                // systemUptime pauses during device sleep, so flush old offset and burst-resync immediately.
                pendingPingSentMs.removeAll()
                sessionGeneration &+= 1
                clockSyncState = .unsynced
                let sync = self.clockSync
                Task { await sync.reset() }
                startClientClockSyncLoop()
            }
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    // MARK: - Host & Join Lifecycle

    public func hostRoom(config: WantedMatchConfig? = nil) {
        disconnect()
        rebuildLocalPeerIdentity(forceFreshPeerID: true)
        if let config {
            self.matchConfig = config
        }
        self.role = .host
        self.phase = .inLobby
        self.roomCode = Self.generateRoomCode()
        self.errorMessage = nil
        self.statusBanner = "Room \(roomCode) is live on local Wi-Fi"

        let hostProfile = localProfile
        self.players = [hostProfile]
        self.syncedPlayerIds = [localPlayerId]
        self.currentDeckSignature = deckSignature(for: faceStore?.activeLocalDeck ?? [])

        let proxy = makeDelegateProxy(isHostRole: true, generation: sessionGeneration)
        let session = MCSession(peer: localPeerID, securityIdentity: nil, encryptionPreference: .optional)
        session.delegate = proxy
        self.mcSession = session

        startAdvertising()
    }

    public func startBrowsing(autoJoinCode: String? = nil) {
        disconnect()
        rebuildLocalPeerIdentity(forceFreshPeerID: true)
        self.role = .client
        self.phase = .browsing
        if let autoJoinCode {
            let cleaned = Self.sanitizeRoomCode(autoJoinCode)
            self.pendingAutoJoinCode = cleaned.count == 4 ? cleaned : nil
        } else {
            self.pendingAutoJoinCode = nil
        }
        self.errorMessage = nil
        self.statusBanner = "Scanning nearby Wi-Fi & Bluetooth..."

        let proxy = makeDelegateProxy(isHostRole: false, generation: sessionGeneration)
        let session = MCSession(peer: localPeerID, securityIdentity: nil, encryptionPreference: .optional)
        session.delegate = proxy
        self.mcSession = session

        let browser = MCNearbyServiceBrowser(peer: localPeerID, serviceType: Self.serviceType)
        browser.delegate = proxy
        browser.startBrowsingForPeers()
        self.browser = browser
    }

    public func joinRoom(_ room: NearbyRoom) {
        guard let entry = discoveredPeersByKey.values.first(where: { $0.room.id == room.id }),
              let session = mcSession,
              let browser = browser else {
            errorMessage = "That room is no longer nearby."
            return
        }
        if let advertisedVersion = entry.protocolVersion,
           advertisedVersion != WireProtocolVersion.current {
            pendingAutoJoinCode = nil
            errorMessage = "That room is running a different version of Minigames. Please update both devices."
            return
        }
        let context = InviteContext(
            roomCode: room.roomCode.uppercased(),
            protocolVersion: WireProtocolVersion.current
        )
        let contextData = try? mainEncoder.encode(context)

        invitingPeer = entry.peer
        phase = .connecting
        roomCode = room.roomCode
        statusBanner = "Connecting to \(room.hostName)..."
        errorMessage = nil
        browser.invitePeer(entry.peer, to: session, withContext: contextData, timeout: 12)

        let targetPeer = entry.peer
        let attemptedCode = room.roomCode
        let gen = sessionGeneration
        connectTimeoutTask?.cancel()
        connectTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 13_000_000_000)
            guard !Task.isCancelled, let self else { return }
            guard self.sessionGeneration == gen,
                  self.role == .client,
                  self.phase == .connecting,
                  self.invitingPeer == targetPeer else {
                return
            }
            self.invitingPeer = nil
            self.pendingAutoJoinCode = nil
            self.roomCode = ""
            self.phase = .browsing
            self.statusBanner = "Scanning nearby Wi-Fi & Bluetooth..."
            self.errorMessage = "Could not connect to room \(attemptedCode). It may be full, in progress, or out of range."
        }
    }

    public func tryJoinByCode(_ code: String) {
        let cleaned = Self.sanitizeRoomCode(code)
        guard cleaned.count == 4 else {
            errorMessage = "Enter a 4-character room code."
            return
        }
        errorMessage = nil
        if let match = nearbyRooms.first(where: { $0.roomCode == cleaned }) {
            pendingAutoJoinCode = cleaned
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
                advertiseDebounceTask?.cancel()
                advertiseDebounceTask = nil
                advertiser?.delegate = nil
                advertiser?.stopAdvertisingPeer()
                advertiser = nil
                lastAdvertisedInfo = nil
            } else {
                startAdvertising()
                broadcastLobbySnapshot()
            }
        } else if role == .client && !inMatch && hostPeer != nil && !isClockLocked {
            startClientClockSyncLoop(burstCount: 4, burstIntervalNs: 60_000_000)
        }
    }

    public func disconnect() {
        sessionGeneration &+= 1
        pingLoopTask?.cancel()
        pingLoopTask = nil
        advertiseDebounceTask?.cancel()
        advertiseDebounceTask = nil
        profileSyncDebounceTask?.cancel()
        profileSyncDebounceTask = nil
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil

        advertiser?.delegate = nil
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        lastAdvertisedInfo = nil
        browser?.delegate = nil
        browser?.stopBrowsingForPeers()
        browser = nil
        mcSession?.delegate = nil
        mcSession?.disconnect()
        mcSession = nil
        delegateProxy?.setHostRole(false)
        delegateProxy = nil

        discoveredPeersByKey.removeAll()
        peerToPlayerId.removeAll()
        playerIdToPeer.removeAll()
        pendingInvitePeers.removeAll()
        hostPeer = nil
        invitingPeer = nil
        nearbyRooms.removeAll()
        players.removeAll()
        syncedPlayerIds.removeAll()
        expectedRemoteDeck.removeAll()
        lastAckedDeckSignature = nil
        inFlightFaceHashes.removeAll()
        pendingPingSentMs.removeAll()
        outgoingSnapshotSeqByKind.removeAll()
        incomingSnapshotSeqByKind.removeAll()
        pendingAutoJoinCode = nil
        roomCode = ""
        role = .idle
        phase = .idle
        statusBanner = nil
        clockSyncState = .unsynced
        faceStore?.clearRemoteSessionFaces()
        let sync = self.clockSync
        Task { await sync.reset() }
    }

    // MARK: - Loopback Test Harness Support

    public func configureForLoopbackHost(roomCode: String = "TEST", players: [PlayerProfile]) {
        self.sessionGeneration &+= 1
        self.role = .host
        self.phase = .inLobby
        self.roomCode = roomCode
        self.players = players
        self.syncedPlayerIds = Set(players.map(\.id))
        self.currentDeckSignature = deckSignature(for: faceStore?.activeLocalDeck ?? [])
        self.outgoingSnapshotSeqByKind.removeAll()
        self.incomingSnapshotSeqByKind.removeAll()
        self.pendingPingSentMs.removeAll()
    }

    public func configureForLoopbackClient(roomCode: String = "TEST", players: [PlayerProfile]) {
        self.sessionGeneration &+= 1
        self.role = .client
        self.phase = .inLobby
        self.roomCode = roomCode
        self.players = players
        self.syncedPlayerIds = Set(players.map(\.id))
        self.expectedRemoteDeck.removeAll()
        self.lastAckedDeckSignature = nil
        self.inFlightFaceHashes.removeAll()
        self.outgoingSnapshotSeqByKind.removeAll()
        self.incomingSnapshotSeqByKind.removeAll()
        self.pendingPingSentMs.removeAll()
    }

    public func receiveLoopbackData(_ data: Data, fromPlayerId: String, receivedAtMs: Int64 = MonotonicClock.nowMs()) {
        processIncomingData(data, fromPeer: nil, overrideSenderId: fromPlayerId, receivedAtMs: receivedAtMs)
    }

    /// Sends an immediate lobby snapshot from the host (used when refreshing peers or in loopback tests).
    public func sendLobbySnapshotNow() {
        broadcastLobbySnapshot()
    }

    // MARK: - Outgoing Message Helpers

    public func broadcast(_ message: WireMessage, reliable: Bool = true) {
        let stamped = stampOutgoingSnapshotSeq(message)
        if let hook = loopbackSendHook {
            if let data = try? mainEncoder.encode(stamped) {
                hook(data, false, nil, reliable)
            }
            return
        }
        guard let session = mcSession else { return }
        let connected = session.connectedPeers
        guard !connected.isEmpty else { return }
        let targets: [MCPeerID]
        if phase == .inMatch && !playerIdToPeer.isEmpty {
            let connectedSet = Set(connected)
            let verified = playerIdToPeer.values.filter { connectedSet.contains($0) }
            targets = verified.isEmpty ? connected : Array(verified)
        } else {
            targets = connected
        }
        sendPrepared(stamped, to: targets, reliable: reliable)
    }

    /// Broadcasts transient state snapshots with `.unreliable` delivery so dropped frames never trigger HOL stalls.
    public func sendUnreliable(_ message: WireMessage) {
        broadcast(message, reliable: false)
    }

    public func sendToHost(_ message: WireMessage, reliable: Bool = true) {
        let stamped = stampOutgoingSnapshotSeq(message)
        if let hook = loopbackSendHook {
            if let data = try? mainEncoder.encode(stamped) {
                hook(data, true, nil, reliable)
            }
            return
        }
        guard let hostPeer else { return }
        sendPrepared(stamped, to: [hostPeer], reliable: reliable)
    }

    public func sendToPlayer(_ playerId: String, message: WireMessage, reliable: Bool = true) {
        let stamped = stampOutgoingSnapshotSeq(message)
        if let hook = loopbackSendHook {
            if let data = try? mainEncoder.encode(stamped) {
                hook(data, false, playerId, reliable)
            }
            return
        }
        guard let peer = playerIdToPeer[playerId] else { return }
        sendPrepared(stamped, to: [peer], reliable: reliable)
    }

    private func send(_ message: WireMessage, to peers: [MCPeerID], reliable: Bool) {
        let stamped = stampOutgoingSnapshotSeq(message)
        sendPrepared(stamped, to: peers, reliable: reliable)
    }

    private func sendPrepared(_ message: WireMessage, to peers: [MCPeerID], reliable: Bool) {
        guard let session = mcSession, !peers.isEmpty else { return }
        transportSender.send(message, to: peers, on: session, reliable: reliable)
    }

    private func sendReply(_ message: WireMessage, toPeer peer: MCPeerID?, fallbackPlayerId: String?, reliable: Bool) {
        if let peer {
            send(message, to: [peer], reliable: reliable)
        } else if let fallbackPlayerId {
            sendToPlayer(fallbackPlayerId, message: message, reliable: reliable)
        }
    }

    private func nextOutgoingSnapshotSeq(for kind: StandingsStreamKind, epoch: UInt64) -> UInt32 {
        let nextSeq: UInt32
        if let previous = outgoingSnapshotSeqByKind[kind], previous.epoch == epoch {
            nextSeq = previous.seq == UInt32.max ? 1 : (previous.seq &+ 1)
        } else {
            nextSeq = 1
        }
        outgoingSnapshotSeqByKind[kind] = (epoch: epoch, seq: nextSeq)
        return nextSeq
    }

    private func stampOutgoingSnapshotSeq(_ message: WireMessage) -> WireMessage {
        switch message {
        case .timberStandingsSync(let epoch, let standings, nil):
            let seq = nextOutgoingSnapshotSeq(for: .timber, epoch: epoch)
            return .timberStandingsSync(epoch: epoch, standings: standings, snapshotSeq: seq)
        case .colorDropStandingsSync(let epoch, let standings, nil):
            let seq = nextOutgoingSnapshotSeq(for: .colorDrop, epoch: epoch)
            return .colorDropStandingsSync(epoch: epoch, standings: standings, snapshotSeq: seq)
        case .mathleticsStandingsSync(let epoch, let standings, nil):
            let seq = nextOutgoingSnapshotSeq(for: .mathletics, epoch: epoch)
            return .mathleticsStandingsSync(epoch: epoch, standings: standings, snapshotSeq: seq)
        case .brainStandingsSync(let epoch, let gameId, let standings, nil):
            let seq = nextOutgoingSnapshotSeq(for: .brain(gameId), epoch: epoch)
            return .brainStandingsSync(epoch: epoch, gameId: gameId, standings: standings, snapshotSeq: seq)
        default:
            return message
        }
    }

    private func shouldAcceptSnapshot(kind: StandingsStreamKind, epoch: UInt64, seq: UInt32?) -> Bool {
        guard let seq else { return true }
        if let previous = incomingSnapshotSeqByKind[kind], previous.epoch == epoch {
            guard seq > previous.seq else { return false }
        }
        incomingSnapshotSeqByKind[kind] = (epoch: epoch, seq: seq)
        return true
    }

    // MARK: - Host Snapshot & Advertising

    private func scheduleDebouncedAdvertising(delayNs: UInt64 = 450_000_000) {
        guard role == .host && phase == .inLobby else { return }
        advertiseDebounceTask?.cancel()
        advertiseDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled else { return }
            self?.startAdvertising()
        }
    }

    private func startAdvertising() {
        advertiseDebounceTask?.cancel()
        advertiseDebounceTask = nil
        guard role == .host, phase == .inLobby, let proxy = delegateProxy else { return }
        let trimmedHost = localDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let info: [String: String] = [
            "code": roomCode,
            "host": Self.utf8Prefix(trimmedHost.isEmpty ? "Host" : trimmedHost, maxBytes: 24),
            "game": selectedGame.rawValue,
            "players": "\(players.count)",
            "v": WireProtocolVersion.current
        ]
        // Avoid tearing down and restarting Bonjour advertising when discovery info is unchanged.
        if advertiser != nil && lastAdvertisedInfo == info {
            return
        }
        advertiser?.delegate = nil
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

    private func makeLobbySnapshotMessage() -> WireMessage {
        let deck = faceStore?.activeLocalDeck ?? []
        return .lobbySnapshot(
            roomCode: roomCode,
            selectedGame: selectedGame,
            config: matchConfig,
            timberConfig: timberConfig,
            mathleticsConfig: mathleticsConfig,
            brainConfig: brainConfig,
            players: players,
            deckManifest: deck,
            syncedPlayerIds: Array(syncedPlayerIds),
            overloadConfig: overloadConfig,
            starSnatchConfig: starSnatchConfig,
            colorDropConfig: colorDropConfig
        )
    }

    private func broadcastLobbySnapshot() {
        guard role == .host else { return }
        broadcast(makeLobbySnapshotMessage(), reliable: true)
    }

    private func startClientClockSyncLoop(burstCount: Int = 8, burstIntervalNs: UInt64 = 80_000_000) {
        pingLoopTask?.cancel()
        let count = max(1, burstCount)
        pingLoopTask = Task { [weak self] in
            // Fast unreliable burst to converge on the hardware-floor minimum RTT link offset.
            for _ in 0..<count {
                guard !Task.isCancelled else { return }
                self?.sendClockPing()
                try? await Task.sleep(nanoseconds: burstIntervalNs)
            }
            // Gentle unreliable keep-alive every 3 seconds to track long-session oscillator drift.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { return }
                self?.sendClockPing()
            }
        }
    }

    private func sendClockPing() {
        guard role == .client, (hostPeer != nil || loopbackSendHook != nil) else { return }
        pingSeq &+= 1
        if pingSeq == 0 { pingSeq = 1 }
        let seq = pingSeq
        let now = MonotonicClock.nowMs()
        pendingPingSentMs = pendingPingSentMs.filter { _, sent in
            let (age, overflow) = now.subtractingReportingOverflow(sent)
            return !overflow && age >= 0 && age <= Self.pendingPingTTLMs
        }
        pendingPingSentMs[seq] = now
        let reportedRtt = clockSyncState.isSynced ? clockSyncState.bestRttMs : nil
        sendToHost(.clockPing(seq: seq, clientSendMs: now, clientRttMs: reportedRtt), reliable: false)
    }

    // MARK: - Incoming Delegate Events (FIFO MainActor serialized, instance-fenced)

    fileprivate func handlePeerStateChange(peer: MCPeerID, state: MCSessionState, on session: MCSession) {
        guard session === self.mcSession else { return }
        switch state {
        case .connected:
            if role == .client {
                connectTimeoutTask?.cancel()
                connectTimeoutTask = nil
                invitingPeer = nil
                pendingAutoJoinCode = nil
                hostPeer = peer
                phase = .inLobby
                browser?.delegate = nil
                browser?.stopBrowsingForPeers()
                browser = nil
                statusBanner = "Connected to room \(roomCode)"
                sendToHost(.hello(profile: localProfile), reliable: true)
                startClientClockSyncLoop()
            } else if role == .host {
                pendingInvitePeers.removeValue(forKey: peer)
                send(makeLobbySnapshotMessage(), to: [peer], reliable: true)
            }

        case .notConnected:
            if role == .client {
                if peer == hostPeer {
                    let wasInMatch = (phase == .inMatch)
                    errorMessage = "Host disconnected from the room."
                    disconnect()
                    if wasInMatch {
                        onHostDisconnected?()
                    }
                } else if phase == .connecting && peer == invitingPeer {
                    connectTimeoutTask?.cancel()
                    connectTimeoutTask = nil
                    let attempted = roomCode
                    invitingPeer = nil
                    roomCode = ""
                    phase = .browsing
                    statusBanner = "Scanning nearby Wi-Fi & Bluetooth..."
                    errorMessage = "Could not join room \(attempted). It may be full, in progress, or on a different version."
                }
            } else if role == .host {
                pendingInvitePeers.removeValue(forKey: peer)
                if let removedPlayerId = peerToPlayerId.removeValue(forKey: peer) {
                    // Guard against a torn-down previous peer evicting a live reconnected session.
                    guard playerIdToPeer[removedPlayerId] == peer else { return }
                    playerIdToPeer.removeValue(forKey: removedPlayerId)
                    players.removeAll { $0.id == removedPlayerId }
                    syncedPlayerIds.remove(removedPlayerId)
                    if phase == .inMatch {
                        onPlayerDisconnectedDuringMatch?(removedPlayerId)
                    } else {
                        scheduleDebouncedAdvertising()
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

    fileprivate func handlePeerRttReport(peer: MCPeerID, rttMs: Int, on session: MCSession) {
        guard session === self.mcSession, role == .host else { return }
        guard let playerId = peerToPlayerId[peer] else { return }
        updateRecordedPeerRtt(playerId: playerId, rttMs: rttMs)
    }

    private func updateRecordedPeerRtt(playerId: String, rttMs: Int) {
        guard let idx = players.firstIndex(where: { $0.id == playerId }) else { return }
        let clamped = max(0, min(9_999, rttMs))
        if players[idx].pingMs != clamped {
            players[idx].pingMs = clamped
        }
    }

    fileprivate func handleIncomingData(_ data: Data, from peer: MCPeerID, on session: MCSession, receivedAtMs: Int64) {
        guard session === self.mcSession else { return }
        processIncomingData(data, fromPeer: peer, overrideSenderId: nil, receivedAtMs: receivedAtMs)
    }

    private func isFromAuthoritativeHost(peer: MCPeerID?) -> Bool {
        role == .client && (peer == nil || peer == hostPeer)
    }

    private func processIncomingData(
        _ data: Data,
        fromPeer peer: MCPeerID?,
        overrideSenderId: String?,
        receivedAtMs: Int64
    ) {
        guard let message = try? mainDecoder.decode(WireMessage.self, from: data) else { return }

        func resolvedSenderId(fallback: String) -> String {
            if let overrideSenderId { return overrideSenderId }
            if let peer, let mapped = peerToPlayerId[peer] { return mapped }
            return fallback
        }

        switch message {
        case .hello(let profile):
            guard role == .host else { return }
            let isExisting = players.contains(where: { $0.id == profile.id })
            guard isExisting || players.count < Self.maxPlayers else { return }
            if let peer {
                if let previousPeer = playerIdToPeer[profile.id], previousPeer != peer {
                    peerToPlayerId.removeValue(forKey: previousPeer)
                }
                peerToPlayerId[peer] = profile.id
                playerIdToPeer[profile.id] = peer
            }
            var cleanProfile = profile
            cleanProfile.isHost = false
            if let idx = players.firstIndex(where: { $0.id == profile.id }) {
                if cleanProfile.pingMs == nil {
                    cleanProfile.pingMs = players[idx].pingMs
                }
                players[idx] = cleanProfile
            } else {
                players.append(cleanProfile)
            }
            scheduleDebouncedAdvertising()
            broadcastLobbySnapshot()

        case .lobbySnapshot(let code, let game, let config, let tConfig, let mConfig, let bConfig, let roster, let deckManifest, let syncedIds, let oConfig, let sConfig, let cConfig):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            self.roomCode = code
            self.selectedGame = game
            self.matchConfig = config
            self.timberConfig = tConfig
            self.mathleticsConfig = mConfig
            self.brainConfig = bConfig
            if let oConfig {
                self.overloadConfig = oConfig
            }
            if let sConfig {
                self.starSnatchConfig = sConfig
            }
            if let cConfig {
                self.colorDropConfig = cConfig
            }
            self.players = roster
            self.syncedPlayerIds = Set(syncedIds)
            handleClientDeckManifest(deckManifest)

        case .playerReady(let playerId, let isReady):
            guard role == .host else { return }
            let senderId = resolvedSenderId(fallback: playerId)
            if let idx = players.firstIndex(where: { $0.id == senderId }),
               players[idx].isReady != isReady {
                players[idx].isReady = isReady
                broadcastLobbySnapshot()
            }

        case .clockPing(let seq, let clientSendMs, let clientRttMs):
            // Loopback fallback path (live MultipeerConnectivity pings are answered straight off transportQueue).
            guard role == .host else { return }
            if let clientRttMs {
                let senderId = resolvedSenderId(fallback: "")
                if !senderId.isEmpty {
                    updateRecordedPeerRtt(playerId: senderId, rttMs: clientRttMs)
                }
            }
            let sendNow = MonotonicClock.nowMs()
            sendReply(
                .clockPong(seq: seq, clientSendMs: clientSendMs, hostRecvMs: receivedAtMs, hostSendMs: sendNow),
                toPeer: peer,
                fallbackPlayerId: overrideSenderId,
                reliable: false
            )

        case .clockPong(let seq, let clientSendMs, let hostRecvMs, let hostSendMs):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            guard let expectedSendMs = pendingPingSentMs.removeValue(forKey: seq),
                  expectedSendMs == clientSendMs else {
                return
            }
            let gen = sessionGeneration
            Task { [weak self] in
                guard let self else { return }
                let updated = await self.clockSync.recordSample(
                    clientSendMs: clientSendMs,
                    hostRecvMs: hostRecvMs,
                    hostSendMs: hostSendMs,
                    clientRecvMs: receivedAtMs
                )
                guard self.sessionGeneration == gen, self.role == .client else { return }
                self.clockSyncState = updated
            }

        case .requestMissingFaces(let requesterId, let hashes):
            guard role == .host, let faceStore else { return }
            let senderId = resolvedSenderId(fallback: requesterId)
            let bounded = Set(hashes.prefix(Self.maxRequestedFaceBatch))
            let payloads = faceStore.makeTransferPayloads(for: bounded)
            for payload in payloads {
                sendReply(.faceAssetChunk(payload: payload), toPeer: peer, fallbackPlayerId: senderId, reliable: true)
            }

        case .faceAssetChunk(let payload):
            guard isFromAuthoritativeHost(peer: peer), let faceStore else { return }
            inFlightFaceHashes.removeValue(forKey: payload.asset.contentHash)
            faceStore.ingestRemoteFacePayload(payload)
            checkAndSendClientFaceAck()

        case .faceSyncAck(let playerId, let signature):
            guard role == .host else { return }
            let senderId = resolvedSenderId(fallback: playerId)
            guard signature == currentDeckSignature else { return }
            // Insert guard breaks the lobbySnapshot <-> faceSyncAck infinite amplification loop.
            guard syncedPlayerIds.insert(senderId).inserted else { return }
            broadcastLobbySnapshot()

        case .matchStarted(let epoch, let config, let deck, let standings, let initialRound):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            phase = .inMatch
            faceStore?.registerRemoteDeckManifest(deck)
            onMatchStarted?(epoch, config, deck, standings, initialRound)

        case .roundStarted(let round):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            onRoundStarted?(round)

        case .tapClaim(let claim):
            guard role == .host else { return }
            let senderId = resolvedSenderId(fallback: claim.playerId)
            onTapClaimReceived?(claim, senderId)
            if let timestampedHandler = onTapClaimReceivedWithTimestamp {
                let verifiedClaim = TapClaimPayload(
                    epoch: claim.epoch,
                    roundIndex: claim.roundIndex,
                    playerId: senderId,
                    normalizedX: claim.normalizedX,
                    normalizedY: claim.normalizedY,
                    syncedElapsedMs: claim.syncedElapsedMs
                )
                timestampedHandler(verifiedClaim, receivedAtMs)
            }

        case .wrongTapNotice(let epoch, let roundIndex, let playerId, let standings):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            onWrongTapNotice?(epoch, roundIndex, playerId, standings)

        case .roundResolved(let resolution):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            onRoundResolved?(resolution)

        case .matchFinished(let epoch, let standings):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            onMatchFinished?(epoch, standings)

        case .timberMatchStarted(let payload):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            incomingSnapshotSeqByKind.removeValue(forKey: .timber)
            phase = .inMatch
            onTimberMatchStarted?(payload)

        case .timberProgress(let update):
            guard role == .host else { return }
            let senderId = resolvedSenderId(fallback: update.playerId)
            onTimberProgressReceived?(update, senderId)

        case .timberStandingsSync(let epoch, let standings, let snapshotSeq):
            guard isFromAuthoritativeHost(peer: peer),
                  shouldAcceptSnapshot(kind: .timber, epoch: epoch, seq: snapshotSeq) else {
                return
            }
            onTimberStandingsSync?(epoch, standings)

        case .timberMatchFinished(let epoch, let finalStandings):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            onTimberMatchFinished?(epoch, finalStandings)

        case .colorDropMatchStarted(let payload):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            incomingSnapshotSeqByKind.removeValue(forKey: .colorDrop)
            phase = .inMatch
            onColorDropMatchStarted?(payload)

        case .colorDropProgress(let update):
            guard role == .host else { return }
            let senderId = resolvedSenderId(fallback: update.playerId)
            onColorDropProgressReceived?(update, senderId)

        case .colorDropStandingsSync(let epoch, let standings, let snapshotSeq):
            guard isFromAuthoritativeHost(peer: peer),
                  shouldAcceptSnapshot(kind: .colorDrop, epoch: epoch, seq: snapshotSeq) else {
                return
            }
            onColorDropStandingsSync?(epoch, standings)

        case .colorDropMatchFinished(let epoch, let finalStandings):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            onColorDropMatchFinished?(epoch, finalStandings)

        case .mathleticsMatchStarted(let payload):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            incomingSnapshotSeqByKind.removeValue(forKey: .mathletics)
            phase = .inMatch
            onMathleticsMatchStarted?(payload)

        case .mathleticsProgress(let update):
            guard role == .host else { return }
            let senderId = resolvedSenderId(fallback: update.playerId)
            onMathleticsProgressReceived?(update, senderId)

        case .mathleticsStandingsSync(let epoch, let standings, let snapshotSeq):
            guard isFromAuthoritativeHost(peer: peer),
                  shouldAcceptSnapshot(kind: .mathletics, epoch: epoch, seq: snapshotSeq) else {
                return
            }
            onMathleticsStandingsSync?(epoch, standings)

        case .mathleticsMatchFinished(let epoch, let finalStandings):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            onMathleticsMatchFinished?(epoch, finalStandings)

        case .brainMatchStarted(let payload):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            incomingSnapshotSeqByKind.removeValue(forKey: .brain(payload.gameId))
            phase = .inMatch
            onBrainMatchStarted?(payload)

        case .brainProgress(let update):
            guard role == .host else { return }
            let senderId = resolvedSenderId(fallback: update.playerId)
            onBrainProgressReceived?(update, senderId)

        case .brainStandingsSync(let epoch, let gameId, let standings, let snapshotSeq):
            guard isFromAuthoritativeHost(peer: peer),
                  shouldAcceptSnapshot(kind: .brain(gameId), epoch: epoch, seq: snapshotSeq) else {
                return
            }
            onBrainStandingsSync?(epoch, gameId, standings)

        case .brainMatchFinished(let epoch, let gameId, let finalStandings):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            onBrainMatchFinished?(epoch, gameId, finalStandings)

        case .overloadMatchStarted(let payload):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            phase = .inMatch
            onOverloadMatchStarted?(payload)

        case .overloadControlAction(let payload):
            guard role == .host else { return }
            let senderId = resolvedSenderId(fallback: payload.playerId)
            onOverloadControlActionReceived?(payload, senderId)

        case .overloadStateSync(let payload):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            onOverloadStateSync?(payload)

        case .overloadMatchFinished(let epoch, let summary):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            onOverloadMatchFinished?(epoch, summary)

        case .starSnatchMatchStarted(let payload):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            phase = .inMatch
            onStarSnatchMatchStarted?(payload)

        case .starSnatchRoundStarted(let descriptor):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            onStarSnatchRoundStarted?(descriptor)

        case .starSnatchClaim(let payload):
            guard role == .host else { return }
            let senderId = resolvedSenderId(fallback: payload.playerId)
            onStarSnatchClaimReceived?(payload, senderId, receivedAtMs)

        case .starSnatchFoul(let payload):
            if role == .host {
                let senderId = resolvedSenderId(fallback: payload.playerId)
                onStarSnatchFoulReceived?(payload, senderId)
            } else if isFromAuthoritativeHost(peer: peer) {
                onStarSnatchFoulReceived?(payload, payload.playerId)
            }

        case .starSnatchRoundResolved(let outcome):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            onStarSnatchRoundResolved?(outcome)

        case .starSnatchMatchFinished(let epoch, let standings):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            onStarSnatchMatchFinished?(epoch, standings)

        case .returnToLobby(let epoch):
            guard isFromAuthoritativeHost(peer: peer) else { return }
            phase = .inLobby
            onReturnToLobby?(epoch)
            if hostPeer != nil && !isClockLocked {
                startClientClockSyncLoop(burstCount: 4, burstIntervalNs: 60_000_000)
            }
        }
    }

    fileprivate func handleFoundPeer(peer: MCPeerID, info: [String: String]?, on browser: MCNearbyServiceBrowser) {
        guard browser === self.browser, role == .client else { return }
        let code = (info?["code"] ?? "LIVE").uppercased()
        let hostName = info?["host"] ?? peer.displayName
        let gameRaw = info?["game"] ?? MinigameID.wanted.rawValue
        let gameId = MinigameID(rawValue: gameRaw) ?? .wanted
        let count = Int(info?["players"] ?? "1") ?? 1
        let protocolVersion = info?["v"]

        let room = NearbyRoom(
            id: "\(peer.displayName)-\(code)",
            roomCode: code,
            hostName: hostName,
            gameId: gameId,
            playerCount: count
        )
        discoveredPeersByKey[peer.displayName] = DiscoveredPeerEntry(
            peer: peer,
            room: room,
            protocolVersion: protocolVersion
        )
        rebuildNearbyRoomsList()

        if let targetCode = pendingAutoJoinCode, targetCode == code, phase == .browsing {
            joinRoom(room)
        }
    }

    fileprivate func handleLostPeer(peer: MCPeerID, on browser: MCNearbyServiceBrowser) {
        guard browser === self.browser else { return }
        discoveredPeersByKey.removeValue(forKey: peer.displayName)
        rebuildNearbyRoomsList()
    }

    fileprivate func handleAdvertiserError(_ message: String, on advertiser: MCNearbyServiceAdvertiser) {
        guard advertiser === self.advertiser else { return }
        self.errorMessage = message
    }

    fileprivate func handleBrowserError(_ message: String, on browser: MCNearbyServiceBrowser) {
        guard browser === self.browser else { return }
        self.errorMessage = message
    }

    fileprivate func handleIncomingInvitation(
        from peer: MCPeerID,
        context: Data?,
        generation: UInt64,
        on advertiser: MCNearbyServiceAdvertiser,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        guard generation == self.sessionGeneration,
              role == .host,
              phase == .inLobby,
              let session = mcSession,
              let context,
              let invite = try? mainDecoder.decode(InviteContext.self, from: context),
              invite.roomCode.uppercased() == roomCode.uppercased() else {
            invitationHandler(false, nil)
            return
        }
        guard invite.protocolVersion == WireProtocolVersion.current else {
            errorMessage = "A nearby player is running an older version of Minigames. Ask them to update."
            invitationHandler(false, nil)
            return
        }

        let nowMs = MonotonicClock.nowMs()
        pendingInvitePeers = pendingInvitePeers.filter { _, acceptedAt in
            let (age, overflow) = nowMs.subtractingReportingOverflow(acceptedAt)
            return !overflow && age >= 0 && age <= Self.pendingInviteTTLMs
        }

        var occupiedPeers = Set(session.connectedPeers)
        occupiedPeers.formUnion(pendingInvitePeers.keys)
        if !occupiedPeers.contains(peer) {
            // Host occupies 1 slot out of `maxPlayers` (Apple's MCSession ceiling is 8 total peers).
            guard (1 + occupiedPeers.count) < Self.maxPlayers else {
                invitationHandler(false, nil)
                return
            }
        }

        pendingInvitePeers[peer] = nowMs
        invitationHandler(true, session)
    }

    // MARK: - Face Sync Helpers

    private func handleClientDeckManifest(_ manifest: [FaceAsset]) {
        guard let faceStore else { return }
        let newSig = deckSignature(for: manifest)
        let manifestHashes = Set(manifest.map(\.contentHash))
        if newSig != deckSignature(for: expectedRemoteDeck) {
            lastAckedDeckSignature = nil
            inFlightFaceHashes = inFlightFaceHashes.filter { manifestHashes.contains($0.key) }
        }

        expectedRemoteDeck = manifest
        faceStore.registerRemoteDeckManifest(manifest)

        let nowMs = MonotonicClock.nowMs()
        inFlightFaceHashes = inFlightFaceHashes.filter { hash, requestedAt in
            guard !faceStore.hasCachedImage(forHash: hash) else { return false }
            let (age, overflow) = nowMs.subtractingReportingOverflow(requestedAt)
            return !overflow && age >= 0 && age <= Self.inFlightFaceTTLMs
        }

        if manifest.allSatisfy({ faceStore.hasCachedImage(forHash: $0.contentHash) }) {
            checkAndSendClientFaceAck()
            return
        }

        var seen = Set<String>()
        var missingToRequest: [String] = []
        for asset in manifest {
            let hash = asset.contentHash
            guard !faceStore.hasCachedImage(forHash: hash),
                  inFlightFaceHashes[hash] == nil,
                  seen.insert(hash).inserted else {
                continue
            }
            inFlightFaceHashes[hash] = nowMs
            missingToRequest.append(hash)
        }
        if !missingToRequest.isEmpty {
            sendToHost(.requestMissingFaces(playerId: localPlayerId, hashes: missingToRequest), reliable: true)
        }
    }

    private func checkAndSendClientFaceAck() {
        guard let faceStore, !expectedRemoteDeck.isEmpty else { return }
        guard expectedRemoteDeck.allSatisfy({ faceStore.hasCachedImage(forHash: $0.contentHash) }) else {
            return
        }
        let sig = deckSignature(for: expectedRemoteDeck)
        guard lastAckedDeckSignature != sig else { return }
        lastAckedDeckSignature = sig
        sendToHost(.faceSyncAck(playerId: localPlayerId, deckSignature: sig), reliable: true)
        if role == .client && hostPeer != nil && !isClockLocked {
            startClientClockSyncLoop(burstCount: 4, burstIntervalNs: 60_000_000)
        }
    }

    private func deckSignature(for assets: [FaceAsset]) -> String {
        assets.map(\.contentHash).joined(separator: "|")
    }

    private func rebuildNearbyRoomsList() {
        nearbyRooms = discoveredPeersByKey.values
            .map(\.room)
            .sorted { $0.roomCode < $1.roomCode }
    }

    private func rebuildLocalPeerIdentity(forceFreshPeerID: Bool = false) {
        let trimmed = localDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let safePrefix = Self.utf8Prefix(trimmed.isEmpty ? "Player" : trimmed, maxBytes: Self.maxPeerDisplayNamePrefixBytes)
        let baseName = safePrefix.isEmpty ? "Player" : safePrefix

        if forceFreshPeerID {
            // A fresh MCPeerID per host/browse session avoids stale Bonjour/MCSession peer caches
            // when switching between hosting and joining on the same devices.
            let nonce = Self.generateRoomCode()
            self.localPeerID = MCPeerID(displayName: "\(baseName)#\(nonce)")
            return
        }

        let suffix = Self.utf8Prefix(localPlayerId, maxBytes: 4)
        let displayName = "\(baseName)#\(suffix)"

        if !usesCustomIdentity,
           let savedName = UserDefaults.standard.string(forKey: Self.peerIDArchiveNameKey),
           savedName == displayName,
           let archivedData = UserDefaults.standard.data(forKey: Self.peerIDArchiveDataKey),
           let restored = try? NSKeyedUnarchiver.unarchivedObject(ofClass: MCPeerID.self, from: archivedData) {
            self.localPeerID = restored
            return
        }

        let peer = MCPeerID(displayName: displayName)
        self.localPeerID = peer

        if !usesCustomIdentity,
           let archived = try? NSKeyedArchiver.archivedData(withRootObject: peer, requiringSecureCoding: true) {
            UserDefaults.standard.set(archived, forKey: Self.peerIDArchiveDataKey)
            UserDefaults.standard.set(displayName, forKey: Self.peerIDArchiveNameKey)
        }
    }

    private func makeDelegateProxy(isHostRole: Bool, generation: UInt64) -> MultipeerDelegateProxy {
        let proxy = MultipeerDelegateProxy(
            owner: self,
            receiveQueue: receiveQueue,
            isHostRole: isHostRole,
            sessionGeneration: generation
        )
        self.delegateProxy = proxy
        return proxy
    }

    private static func sanitizeRoomCode(_ code: String) -> String {
        let scalars = code.uppercased().unicodeScalars.filter { scalar in
            (scalar >= "A" && scalar <= "Z") || (scalar >= "0" && scalar <= "9")
        }
        return String(String.UnicodeScalarView(scalars).prefix(4))
    }

    private static func utf8Prefix(_ text: String, maxBytes: Int) -> String {
        guard maxBytes > 0 else { return "" }
        var result = ""
        var byteCount = 0
        for character in text {
            let charBytes = String(character).utf8.count
            if byteCount + charBytes > maxBytes {
                break
            }
            result.append(character)
            byteCount += charBytes
        }
        return result
    }

    private static func generateRoomCode() -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<4).compactMap { _ in chars.randomElement() })
    }
}

// MARK: - Serialized Background Transport Sender

private final class SerialTransportSender: @unchecked Sendable {
    private let queue: DispatchQueue
    private let encoder = JSONEncoder()

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    func send(_ message: WireMessage, to peers: [MCPeerID], on session: MCSession, reliable: Bool) {
        let mode: MCSessionSendDataMode = reliable ? .reliable : .unreliable
        queue.async {
            guard !peers.isEmpty, let data = try? self.encoder.encode(message) else { return }
            try? session.send(data, toPeers: peers, with: mode)
        }
    }
}

// MARK: - Thread-Safe FIFO Delegate Bridge

private final class MultipeerDelegateProxy: NSObject,
    MCSessionDelegate,
    MCNearbyServiceAdvertiserDelegate,
    MCNearbyServiceBrowserDelegate,
    @unchecked Sendable {

    private weak var owner: P2PMultiplayerSession?
    private let receiveQueue: DispatchQueue
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var isHostRole: Bool
    private let sessionGeneration: UInt64

    init(
        owner: P2PMultiplayerSession,
        receiveQueue: DispatchQueue,
        isHostRole: Bool,
        sessionGeneration: UInt64
    ) {
        self.owner = owner
        self.receiveQueue = receiveQueue
        self.isHostRole = isHostRole
        self.sessionGeneration = sessionGeneration
    }

    func setHostRole(_ isHost: Bool) {
        receiveQueue.async {
            self.isHostRole = isHost
        }
    }

    func session(
        _ session: MCSession,
        didReceiveCertificate certificate: [Any]?,
        fromPeer peerID: MCPeerID,
        certificateHandler: @escaping (Bool) -> Void
    ) {
        // Accept ephemeral local MultipeerConnectivity TLS certificates (room code & protocol
        // validation are enforced at invitation time). Without this callback, iOS rejects peer handshakes.
        certificateHandler(true)
    }

    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        receiveQueue.async { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.owner?.handlePeerStateChange(peer: peerID, state: state, on: session)
                }
            }
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        // Capture monotonic timestamp immediately on the MultipeerConnectivity receive thread
        // before queuing so clock-sync RTT excludes MainActor scheduling jitter.
        let recvMs = MonotonicClock.nowMs()
        receiveQueue.async { [weak self] in
            guard let self else { return }
            if self.isHostRole && data.count <= 256,
               let message = try? self.decoder.decode(WireMessage.self, from: data),
               case .clockPing(let seq, let clientSendMs, let clientRttMs) = message {
                let sendNow = MonotonicClock.nowMs()
                let pong = WireMessage.clockPong(
                    seq: seq,
                    clientSendMs: clientSendMs,
                    hostRecvMs: recvMs,
                    hostSendMs: sendNow
                )
                if let pongData = try? self.encoder.encode(pong) {
                    try? session.send(pongData, toPeers: [peerID], with: .unreliable)
                }
                if let clientRttMs {
                    DispatchQueue.main.async { [weak self] in
                        MainActor.assumeIsolated {
                            self?.owner?.handlePeerRttReport(peer: peerID, rttMs: clientRttMs, on: session)
                        }
                    }
                }
                return
            }

            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.owner?.handleIncomingData(data, from: peerID, on: session, receivedAtMs: recvMs)
                }
            }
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
        let gen = sessionGeneration
        receiveQueue.async { [weak self] in
            guard let self else {
                DispatchQueue.main.async {
                    invitationHandler(false, nil)
                }
                return
            }
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    if let owner = self?.owner {
                        owner.handleIncomingInvitation(
                            from: peerID,
                            context: context,
                            generation: gen,
                            on: advertiser,
                            invitationHandler: invitationHandler
                        )
                    } else {
                        invitationHandler(false, nil)
                    }
                }
            }
        }
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        let msg = "Could not host local room: \(error.localizedDescription)"
        receiveQueue.async { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.owner?.handleAdvertiserError(msg, on: advertiser)
                }
            }
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        receiveQueue.async { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.owner?.handleFoundPeer(peer: peerID, info: info, on: browser)
                }
            }
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        receiveQueue.async { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.owner?.handleLostPeer(peer: peerID, on: browser)
                }
            }
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        let msg = "Could not scan nearby rooms: \(error.localizedDescription)"
        receiveQueue.async { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.owner?.handleBrowserError(msg, on: browser)
                }
            }
        }
    }
}

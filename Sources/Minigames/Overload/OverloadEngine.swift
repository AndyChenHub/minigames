import Foundation

/// Physical interaction type for a single reactor deck instrument in OVERLOAD!.
/// Every control completes in one direct thumb tap with zero drag sliders.
public enum OverloadControlKind: String, Codable, Hashable, Sendable {
    /// Two-state switch (`0` = OFF, `1` = ON).
    case toggle
    /// Three-step discrete selector (`1`, `2`, `3`) rendered as direct inline pill buttons.
    case level
    /// Momentary trigger button (`newValue` = `1`).
    case press
}

/// Four distinct color-coded reactor subsystems across the 32-module catalog.
public enum OverloadModuleAccent: String, Codable, Hashable, CaseIterable, Sendable {
    case amber
    case cyan
    case emerald
    case rose

    public var primaryHex: UInt32 {
        switch self {
        case .amber: return 0xF59E0B
        case .cyan: return 0x38BDF8
        case .emerald: return 0x2ED47A
        case .rose: return 0xF43F5E
        }
    }

    public var deepHex: UInt32 {
        switch self {
        case .amber: return 0x3B2308
        case .cyan: return 0x0B283A
        case .emerald: return 0x0B2F1D
        case .rose: return 0x3A101B
        }
    }

    public var subsystemLabel: String {
        switch self {
        case .amber: return "Thermal"
        case .cyan: return "Cryo"
        case .emerald: return "Optics"
        case .rose: return "Surge"
        }
    }
}

/// Static blueprint describing one uniquely indexed control module (`0..<32`).
/// Only `id: UInt8` crosses the wireless link; labels and symbols resolve locally.
public struct OverloadModuleSpec: Identifiable, Hashable, Sendable {
    public let id: UInt8
    public let name: String
    public let kind: OverloadControlKind
    public let symbolName: String
    public let accent: OverloadModuleAccent

    public init(
        id: UInt8,
        name: String,
        kind: OverloadControlKind,
        symbolName: String,
        accent: OverloadModuleAccent
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.symbolName = symbolName
        self.accent = accent
    }

    /// Short uppercase action cue rendered directly inside directive banners.
    public func targetBadgeText(for targetValue: UInt8) -> String {
        switch kind {
        case .toggle:
            return targetValue == 0 ? "OFF" : "ON"
        case .level:
            return "LVL \(max(1, min(3, Int(targetValue))))"
        case .press:
            return "TAP"
        }
    }

    /// Plain spoken command phrased for quick shouting and VoiceOver clarity.
    public func spokenInstruction(for targetValue: UInt8) -> String {
        switch kind {
        case .toggle:
            return "Flip \(name.lowercased()) \(targetValue == 0 ? "off" : "on")"
        case .level:
            return "Set \(name.lowercased()) to \(max(1, min(3, Int(targetValue))))"
        case .press:
            return "Tap \(name.lowercased())"
        }
    }
}

/// Static catalog of 32 phonetically distinct single-word modules (8 per subsystem).
/// Supports up to 8 simultaneous players holding 4 unique controls with zero overlap.
public enum OverloadCatalog {
    public static let modules: [OverloadModuleSpec] = [
        // Thermal (.amber) — 0...7
        OverloadModuleSpec(id: 0, name: "TURBINE", kind: .level, symbolName: "fanblades.fill", accent: .amber),
        OverloadModuleSpec(id: 1, name: "BOILER", kind: .toggle, symbolName: "flame.fill", accent: .amber),
        OverloadModuleSpec(id: 2, name: "IGNITE", kind: .press, symbolName: "bolt.fill", accent: .amber),
        OverloadModuleSpec(id: 3, name: "THROTTLE", kind: .level, symbolName: "speedometer", accent: .amber),
        OverloadModuleSpec(id: 4, name: "SOLAR", kind: .toggle, symbolName: "sun.max.fill", accent: .amber),
        OverloadModuleSpec(id: 5, name: "THRUST", kind: .press, symbolName: "arrow.up.circle.fill", accent: .amber),
        OverloadModuleSpec(id: 6, name: "PISTON", kind: .level, symbolName: "gearshape.fill", accent: .amber),
        OverloadModuleSpec(id: 7, name: "ANCHOR", kind: .toggle, symbolName: "lock.fill", accent: .amber),

        // Cryo (.cyan) — 8...15
        OverloadModuleSpec(id: 8, name: "COOLANT", kind: .level, symbolName: "snowflake", accent: .cyan),
        OverloadModuleSpec(id: 9, name: "VALVE", kind: .toggle, symbolName: "drop.fill", accent: .cyan),
        OverloadModuleSpec(id: 10, name: "PURGE", kind: .press, symbolName: "wind", accent: .cyan),
        OverloadModuleSpec(id: 11, name: "PRISM", kind: .level, symbolName: "diamond.fill", accent: .cyan),
        OverloadModuleSpec(id: 12, name: "FREEZER", kind: .toggle, symbolName: "thermometer.snowflake", accent: .cyan),
        OverloadModuleSpec(id: 13, name: "SIPHON", kind: .press, symbolName: "arrow.triangle.2.circlepath", accent: .cyan),
        OverloadModuleSpec(id: 14, name: "HYDRO", kind: .level, symbolName: "humidity.fill", accent: .cyan),
        OverloadModuleSpec(id: 15, name: "FLOODGATE", kind: .toggle, symbolName: "water.waves", accent: .cyan),

        // Optics (.emerald) — 16...23
        OverloadModuleSpec(id: 16, name: "SHIELD", kind: .toggle, symbolName: "shield.fill", accent: .emerald),
        OverloadModuleSpec(id: 17, name: "GYRO", kind: .level, symbolName: "gyroscope", accent: .emerald),
        OverloadModuleSpec(id: 18, name: "CALIBRATE", kind: .press, symbolName: "scope", accent: .emerald),
        OverloadModuleSpec(id: 19, name: "RADAR", kind: .level, symbolName: "dot.radiowaves.left.and.right", accent: .emerald),
        OverloadModuleSpec(id: 20, name: "OPTICS", kind: .toggle, symbolName: "eye.fill", accent: .emerald),
        OverloadModuleSpec(id: 21, name: "SYNC", kind: .press, symbolName: "tuningfork", accent: .emerald),
        OverloadModuleSpec(id: 22, name: "MATRIX", kind: .level, symbolName: "square.grid.2x2.fill", accent: .emerald),
        OverloadModuleSpec(id: 23, name: "BATTERY", kind: .toggle, symbolName: "battery.100", accent: .emerald),

        // Surge (.rose) — 24...31
        OverloadModuleSpec(id: 24, name: "ALARM", kind: .press, symbolName: "bell.fill", accent: .rose),
        OverloadModuleSpec(id: 25, name: "LASER", kind: .level, symbolName: "rays", accent: .rose),
        OverloadModuleSpec(id: 26, name: "BREAKER", kind: .toggle, symbolName: "power", accent: .rose),
        OverloadModuleSpec(id: 27, name: "INJECT", kind: .press, symbolName: "eyedropper.full", accent: .rose),
        OverloadModuleSpec(id: 28, name: "STATIC", kind: .level, symbolName: "waveform.path.ecg", accent: .rose),
        OverloadModuleSpec(id: 29, name: "CLAMP", kind: .toggle, symbolName: "wrench.and.screwdriver.fill", accent: .rose),
        OverloadModuleSpec(id: 30, name: "PULSE", kind: .press, symbolName: "bolt.circle.fill", accent: .rose),
        OverloadModuleSpec(id: 31, name: "QUARTZ", kind: .level, symbolName: "hexagon.fill", accent: .rose)
    ]

    public static func module(for id: UInt8) -> OverloadModuleSpec {
        let index = Int(id)
        if index >= 0 && index < modules.count {
            return modules[index]
        }
        return modules[0]
    }
}

/// Shared pure balancing curves and deterministic helpers for OVERLOAD!.
public enum OverloadRules {
    public static let maxShields: Int = 3
    public static let soloPanelSize: Int = 6
    public static let coopPanelSize: Int = 4
    public static let maxCoopPlayers: Int = 8
    /// Grace window after losing a shield so simultaneous fuse expiries never wipe 3 -> 0 at once.
    public static let hullInvulnerabilityMs: Int64 = 900
    public static let teammateRoutingProbability: Double = 0.75
    public static let normalHintThreshold: Double = 0.25
    public static let hardJitterThreshold: Double = 0.35

    public static func sectorGoal(playerCount: Int) -> Int {
        4 + max(1, playerCount) * 2
    }

    public static func fuseDurationMs(sector: Int, difficulty: Int, isSolo: Bool) -> Int64 {
        let step = max(0, sector - 1)
        let isHard = difficulty >= 2
        if isSolo {
            if isHard {
                return Int64(max(2_900, 5_600 - step * 480))
            }
            return Int64(max(3_600, 7_200 - step * 520))
        }
        if isHard {
            return Int64(max(3_800, 7_400 - step * 650))
        }
        return Int64(max(4_800, 9_500 - step * 650))
    }

    public static func desiredSoloDirectiveCount(difficulty: Int, totalFixes: Int) -> Int {
        if difficulty >= 2 {
            return 2
        }
        return totalFixes < 2 ? 1 : 2
    }

    public static func normalizedInputValue(_ rawValue: UInt8, for kind: OverloadControlKind) -> UInt8? {
        switch kind {
        case .toggle:
            return rawValue <= 1 ? rawValue : nil
        case .level:
            return (1...3).contains(rawValue) ? rawValue : nil
        case .press:
            return rawValue == 1 ? 1 : nil
        }
    }

    public static func initialValue(for kind: OverloadControlKind, rng: inout SplitMix64) -> UInt8 {
        switch kind {
        case .toggle:
            return UInt8(rng.nextInt(in: 0...1))
        case .level:
            return UInt8(rng.nextInt(in: 1...3))
        case .press:
            return 0
        }
    }

    /// Picks a target state strictly distinct from `currentValue` for stateful controls.
    public static func nextTargetValue(
        for kind: OverloadControlKind,
        currentValue: UInt8,
        rng: inout SplitMix64
    ) -> UInt8 {
        switch kind {
        case .toggle:
            return currentValue == 0 ? 1 : 0
        case .level:
            let clamped = (1...3).contains(currentValue) ? currentValue : 1
            let choices = ([1, 2, 3] as [UInt8]).filter { $0 != clamped }
            return choices[rng.nextInt(in: 0...(choices.count - 1))]
        case .press:
            return 1
        }
    }

    public static func dealPanels(
        for playerIds: [String],
        rng: inout SplitMix64
    ) -> [OverloadPanelAssignment] {
        let uniqueIds = deduplicatedPlayerIds(playerIds)
        let cappedIds = Array(uniqueIds.prefix(maxCoopPlayers))
        let countPerPlayer = cappedIds.count <= 1 ? soloPanelSize : coopPanelSize
        let shuffledIds = rng.shuffled(OverloadCatalog.modules.map(\.id))

        var cursor = 0
        var assignments: [OverloadPanelAssignment] = []
        assignments.reserveCapacity(cappedIds.count)
        for pid in cappedIds {
            let end = min(shuffledIds.count, cursor + countPerPlayer)
            let slice = cursor < end ? Array(shuffledIds[cursor..<end]) : []
            cursor = end
            assignments.append(OverloadPanelAssignment(playerId: pid, controlIds: slice))
        }
        return assignments
    }

    public static func deduplicatedPlayerIds(_ ids: [String]) -> [String] {
        var seen: Set<String> = []
        var ordered: [String] = []
        ordered.reserveCapacity(ids.count)
        for id in ids where !seen.contains(id) {
            seen.insert(id)
            ordered.append(id)
        }
        return ordered
    }
}

/// Output emitted whenever an action, expiry, or crew change advances `OverloadEngine`.
public struct OverloadTransition: Sendable, Equatable {
    public let snapshot: OverloadStateSnapshot
    public let summary: OverloadTeamSummary?

    public init(snapshot: OverloadStateSnapshot, summary: OverloadTeamSummary?) {
        self.snapshot = snapshot
        self.summary = summary
    }
}

/// End-of-shift accolade computed deterministically from player contribution statistics.
public struct OverloadCrewAward: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let symbolName: String
    public let accentHex: UInt32
    public let player: OverloadPlayerStat

    public init(
        id: String,
        title: String,
        detail: String,
        symbolName: String,
        accentHex: UInt32,
        player: OverloadPlayerStat
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.symbolName = symbolName
        self.accentHex = accentHex
        self.player = player
    }

    public static func accuracyPercent(for stat: OverloadPlayerStat) -> Int {
        let total = stat.fixes + stat.wrongTaps
        guard total > 0 else { return 100 }
        return Int((Double(stat.fixes) / Double(total) * 100.0).rounded())
    }

    public static func compute(from stats: [OverloadPlayerStat]) -> [OverloadCrewAward] {
        let contributors = stats.filter { $0.fixes > 0 }
        guard !contributors.isEmpty else { return [] }

        var awards: [OverloadCrewAward] = []
        var claimedIds: Set<String> = []

        // 1. Workhorse — highest fixes completed
        if let workhorse = contributors.max(by: { lhs, rhs in
            if lhs.fixes != rhs.fixes { return lhs.fixes < rhs.fixes }
            if lhs.wrongTaps != rhs.wrongTaps { return lhs.wrongTaps > rhs.wrongTaps }
            return lhs.playerId > rhs.playerId
        }) {
            let label = workhorse.fixes == 1 ? "1 fix" : "\(workhorse.fixes) fixes"
            awards.append(
                OverloadCrewAward(
                    id: "workhorse",
                    title: "Workhorse",
                    detail: label,
                    symbolName: "wrench.and.screwdriver.fill",
                    accentHex: 0x2ED47A,
                    player: workhorse
                )
            )
            claimedIds.insert(workhorse.playerId)
        }

        // 2. Clutch Saver — tightest remaining fuse margin
        let withMargins = contributors.filter { $0.tightestMarginMs != nil }
        let clutchPool = withMargins.filter { !claimedIds.contains($0.playerId) }
        let clutchCandidates = clutchPool.isEmpty ? withMargins : clutchPool
        if let clutch = clutchCandidates.min(by: { lhs, rhs in
            let lm = lhs.tightestMarginMs ?? Int.max
            let rm = rhs.tightestMarginMs ?? Int.max
            if lm != rm { return lm < rm }
            if lhs.fixes != rhs.fixes { return lhs.fixes > rhs.fixes }
            return lhs.playerId < rhs.playerId
        }), let marginMs = clutch.tightestMarginMs {
            let detail = marginMs < 1_000
                ? "\(marginMs) ms left"
                : String(format: "%.1fs left", Double(marginMs) / 1_000.0)
            awards.append(
                OverloadCrewAward(
                    id: "clutch",
                    title: "Clutch Saver",
                    detail: detail,
                    symbolName: "bolt.heart.fill",
                    accentHex: 0xFFBE2E,
                    player: clutch
                )
            )
            claimedIds.insert(clutch.playerId)
        }

        // 3. Coolest Head — cleanest accuracy among active fixers
        let cleanPool = contributors.filter { !claimedIds.contains($0.playerId) }
        let cleanCandidates = cleanPool.isEmpty ? contributors : cleanPool
        if let coolest = cleanCandidates.max(by: { lhs, rhs in
            let la = accuracyPercent(for: lhs)
            let ra = accuracyPercent(for: rhs)
            if la != ra { return la < ra }
            if lhs.fixes != rhs.fixes { return lhs.fixes < rhs.fixes }
            return lhs.playerId > rhs.playerId
        }) {
            awards.append(
                OverloadCrewAward(
                    id: "coolest",
                    title: "Coolest Head",
                    detail: "\(accuracyPercent(for: coolest))% clean",
                    symbolName: "snowflake",
                    accentHex: 0x38BDF8,
                    player: coolest
                )
            )
        }

        return awards
    }
}

/// Pure deterministic OVERLOAD! state machine shared verbatim by Solo play and `OverloadCoopArbiter`.
public struct OverloadEngine: Sendable {
    private struct MutableStat: Sendable {
        let playerId: String
        let displayName: String
        let character: PlayableCharacter
        var fixes: Int = 0
        var wrongTaps: Int = 0
        var tightestMarginMs: Int? = nil

        func frozen() -> OverloadPlayerStat {
            OverloadPlayerStat(
                playerId: playerId,
                displayName: displayName,
                character: character,
                fixes: fixes,
                wrongTaps: wrongTaps,
                tightestMarginMs: tightestMarginMs
            )
        }
    }

    public let epoch: UInt64
    public let config: OverloadConfig
    public let seed: UInt64
    public private(set) var startHostMs: Int64
    public private(set) var version: UInt64 = 1
    public private(set) var isFinished: Bool = false
    public private(set) var didWin: Bool = false

    private var rng: SplitMix64
    private var isSoloSession: Bool
    private var rosterOrder: [String] = []
    private var activePlayerIds: [String] = []
    private var statsById: [String: MutableStat] = [:]
    private var assignments: [OverloadPanelAssignment] = []
    private var ownerByControlId: [UInt8: String] = [:]
    private var controlValues: [UInt8: UInt8] = [:]
    private var directives: [OverloadDirective] = []

    private var sector: Int = 1
    private var sectorsCleared: Int = 0
    private var sectorProgress: Int = 0
    private var sectorGoal: Int = 6
    private var shields: Int = OverloadRules.maxShields
    private let maxShields: Int
    private var tookDamageInCurrentSector: Bool = false
    private var invulnerableUntilHostMs: Int64 = Int64.min

    private var teamScore: Int = 0
    private var teamCombo: Int = 0
    private var bestCombo: Int = 0
    private var totalFixes: Int = 0
    private var heat: Double = 0.16

    private var nextDirectiveId: UInt64 = 1
    private var nextEventId: UInt64 = 1
    private var lastEvent: OverloadEvent? = nil

    public init(
        epoch: UInt64,
        config: OverloadConfig,
        seed: UInt64,
        startHostMs: Int64,
        players: [PlayerProfile]
    ) {
        self.epoch = epoch
        self.config = config
        self.seed = seed
        self.startHostMs = startHostMs
        self.maxShields = config.maxShields
        self.shields = config.maxShields
        self.rng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: 0x4F56_4552_4C4F_4144))

        var deduplicatedProfiles: [PlayerProfile] = []
        var seen: Set<String> = []
        for profile in players where !seen.contains(profile.id) {
            seen.insert(profile.id)
            deduplicatedProfiles.append(profile)
            if deduplicatedProfiles.count >= OverloadRules.maxCoopPlayers {
                break
            }
        }
        if deduplicatedProfiles.isEmpty {
            deduplicatedProfiles = [PlayerProfile(id: "solo", displayName: "Player", isHost: true)]
        }

        self.isSoloSession = deduplicatedProfiles.count == 1
        for profile in deduplicatedProfiles {
            let trimmed = profile.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = trimmed.isEmpty ? profile.character.displayName : trimmed
            rosterOrder.append(profile.id)
            activePlayerIds.append(profile.id)
            statsById[profile.id] = MutableStat(
                playerId: profile.id,
                displayName: name,
                character: profile.character
            )
        }

        self.sectorGoal = OverloadRules.sectorGoal(playerCount: activePlayerIds.count)
        self.assignments = OverloadRules.dealPanels(for: activePlayerIds, rng: &self.rng)
        rebuildOwnershipIndex()
        for assignment in assignments {
            for controlId in assignment.controlIds {
                let spec = OverloadCatalog.module(for: controlId)
                controlValues[controlId] = OverloadRules.initialValue(for: spec.kind, rng: &self.rng)
            }
        }

        populateMissingDirectives(issuedAtHostMs: startHostMs)
    }

    public func currentSnapshot() -> OverloadStateSnapshot {
        OverloadStateSnapshot(
            epoch: epoch,
            version: version,
            sector: sector,
            sectorProgress: sectorProgress,
            sectorGoal: sectorGoal,
            shields: shields,
            maxShields: maxShields,
            teamScore: teamScore,
            teamCombo: teamCombo,
            bestCombo: bestCombo,
            totalFixes: totalFixes,
            heat: heat,
            assignments: assignments,
            controlValues: controlValues,
            directives: directives,
            lastEvent: lastEvent
        )
    }

    public func currentSummary() -> OverloadTeamSummary {
        var frozenStats: [OverloadPlayerStat] = []
        frozenStats.reserveCapacity(rosterOrder.count)
        for pid in rosterOrder {
            if let stat = statsById[pid] {
                frozenStats.append(stat.frozen())
            }
        }
        frozenStats.sort { lhs, rhs in
            if lhs.fixes != rhs.fixes { return lhs.fixes > rhs.fixes }
            if lhs.wrongTaps != rhs.wrongTaps { return lhs.wrongTaps < rhs.wrongTaps }
            return lhs.playerId < rhs.playerId
        }
        return OverloadTeamSummary(
            victory: didWin,
            teamScore: teamScore,
            sectorsCleared: sectorsCleared,
            reachedSector: sector,
            totalFixes: totalFixes,
            bestCombo: bestCombo,
            shieldsRemaining: shields,
            playerStats: frozenStats
        )
    }

    /// Shifts all active host timestamps forward when Solo play resumes from pause.
    public mutating func shiftClocks(by deltaMs: Int64) {
        guard deltaMs > 0, !isFinished else { return }
        startHostMs &+= deltaMs
        if invulnerableUntilHostMs != Int64.min {
            invulnerableUntilHostMs &+= deltaMs
        }
        directives = directives.map { dir in
            OverloadDirective(
                id: dir.id,
                viewerPlayerId: dir.viewerPlayerId,
                ownerPlayerId: dir.ownerPlayerId,
                controlId: dir.controlId,
                targetValue: dir.targetValue,
                issuedHostMs: dir.issuedHostMs &+ deltaMs,
                deadlineHostMs: dir.deadlineHostMs &+ deltaMs
            )
        }
        version &+= 1
    }

    /// Applies one player's verified tap to a module on their own assigned panel.
    public mutating func applyAction(
        senderPlayerId: String,
        controlId: UInt8,
        newValue: UInt8,
        nowHostMs: Int64
    ) -> OverloadTransition? {
        guard !isFinished else { return nil }
        guard ownerByControlId[controlId] == senderPlayerId else { return nil }

        let spec = OverloadCatalog.module(for: controlId)
        guard let validValue = OverloadRules.normalizedInputValue(newValue, for: spec.kind) else {
            return nil
        }

        let previousValue = controlValues[controlId] ?? 0
        let matchIndex = directives.firstIndex {
            $0.controlId == controlId && $0.targetValue == validValue
        }

        // Ignore redundant taps on the already-selected level/toggle when not fulfilling an order.
        if spec.kind != .press && previousValue == validValue && matchIndex == nil {
            return nil
        }

        if spec.kind != .press {
            controlValues[controlId] = validValue
        }

        let effectiveNow = max(nowHostMs, startHostMs)

        if let idx = matchIndex {
            let completed = directives.remove(at: idx)
            let totalWindowMs = max(1, Int(completed.deadlineHostMs - completed.issuedHostMs))
            let remainingMs = max(0, Int(completed.deadlineHostMs - effectiveNow))
            let fuseBonus = Int((Double(min(remainingMs, totalWindowMs)) / Double(totalWindowMs) * 60.0).rounded())
            let points = 100 + fuseBonus + teamCombo * 15

            teamCombo += 1
            if teamCombo > bestCombo {
                bestCombo = teamCombo
            }
            teamScore += points
            totalFixes += 1
            sectorProgress += 1
            heat = DeterministicMath.clamp(heat - 0.16, min: 0.08, max: 0.98)

            if var stat = statsById[senderPlayerId] {
                stat.fixes += 1
                if let existing = stat.tightestMarginMs {
                    stat.tightestMarginMs = min(existing, remainingMs)
                } else {
                    stat.tightestMarginMs = remainingMs
                }
                statsById[senderPlayerId] = stat
            }

            if sectorProgress >= sectorGoal {
                let clearedSector = sector
                sectorsCleared += 1
                var restoredShield = false
                if !tookDamageInCurrentSector && shields < maxShields {
                    shields += 1
                    restoredShield = true
                }

                if config.targetSectors > 0 && sectorsCleared >= config.targetSectors {
                    isFinished = true
                    didWin = true
                    directives.removeAll()
                    heat = 0.05
                    lastEvent = makeEvent(
                        kind: .sectorCleared,
                        actorPlayerId: senderPlayerId,
                        controlId: controlId,
                        pointsDelta: points,
                        message: "Sector \(clearedSector) stabilized"
                    )
                    version &+= 1
                    return OverloadTransition(snapshot: currentSnapshot(), summary: currentSummary())
                }

                sector += 1
                sectorProgress = 0
                sectorGoal = OverloadRules.sectorGoal(playerCount: activePlayerIds.count)
                tookDamageInCurrentSector = false
                heat = DeterministicMath.clamp(heat - 0.24, min: 0.12, max: 0.90)
                directives.removeAll()
                populateMissingDirectives(issuedAtHostMs: effectiveNow)

                let note = restoredShield
                    ? "Sector \(clearedSector) cleared · +1 shield"
                    : "Sector \(clearedSector) cleared"
                lastEvent = makeEvent(
                    kind: .sectorCleared,
                    actorPlayerId: senderPlayerId,
                    controlId: controlId,
                    pointsDelta: points,
                    message: note
                )
                version &+= 1
                return OverloadTransition(snapshot: currentSnapshot(), summary: nil)
            }

            populateMissingDirectives(issuedAtHostMs: effectiveNow)
            let actorName = statsById[senderPlayerId]?.displayName ?? "Crew"
            lastEvent = makeEvent(
                kind: .fixed,
                actorPlayerId: senderPlayerId,
                controlId: controlId,
                pointsDelta: points,
                message: isSoloSession ? "\(spec.name) locked" : "\(actorName) locked \(spec.name)"
            )
            version &+= 1
            return OverloadTransition(snapshot: currentSnapshot(), summary: nil)
        }

        // Wrong tap: reset team combo and bump reactor heat without directly removing a shield.
        teamCombo = 0
        heat = DeterministicMath.clamp(heat + 0.09, min: 0.08, max: 0.98)
        if var stat = statsById[senderPlayerId] {
            stat.wrongTaps += 1
            statsById[senderPlayerId] = stat
        }
        lastEvent = makeEvent(
            kind: .wrongTap,
            actorPlayerId: senderPlayerId,
            controlId: controlId,
            pointsDelta: 0,
            message: "\(spec.name) not requested"
        )
        version &+= 1
        return OverloadTransition(snapshot: currentSnapshot(), summary: nil)
    }

    /// Expires any directives whose deadline has passed at `nowHostMs`, applying the 0.9s hull grace window.
    public mutating func processExpirations(nowHostMs: Int64) -> OverloadTransition? {
        guard !isFinished, nowHostMs >= startHostMs else { return nil }

        var expired: [OverloadDirective] = []
        var surviving: [OverloadDirective] = []
        for dir in directives {
            if nowHostMs >= dir.deadlineHostMs {
                expired.append(dir)
            } else {
                surviving.append(dir)
            }
        }
        guard !expired.isEmpty else { return nil }

        directives = surviving
        teamCombo = 0
        heat = DeterministicMath.clamp(heat + 0.26, min: 0.12, max: 1.0)

        var damagedShield = false
        if nowHostMs >= invulnerableUntilHostMs {
            shields = max(0, shields - 1)
            tookDamageInCurrentSector = true
            invulnerableUntilHostMs = nowHostMs + OverloadRules.hullInvulnerabilityMs
            damagedShield = true
        }

        let primaryExpired = expired[0]
        let spec = OverloadCatalog.module(for: primaryExpired.controlId)

        if shields <= 0 {
            isFinished = true
            didWin = false
            directives.removeAll()
            heat = 1.0
            lastEvent = makeEvent(
                kind: .expired,
                actorPlayerId: primaryExpired.ownerPlayerId,
                controlId: primaryExpired.controlId,
                pointsDelta: 0,
                message: "\(spec.name) blew the hull"
            )
            version &+= 1
            return OverloadTransition(snapshot: currentSnapshot(), summary: currentSummary())
        }

        populateMissingDirectives(issuedAtHostMs: nowHostMs)
        let suffix = damagedShield ? "missed · -1 shield" : "missed · hull braced"
        lastEvent = makeEvent(
            kind: .expired,
            actorPlayerId: primaryExpired.ownerPlayerId,
            controlId: primaryExpired.controlId,
            pointsDelta: 0,
            message: "\(spec.name) \(suffix)"
        )
        version &+= 1
        return OverloadTransition(snapshot: currentSnapshot(), summary: nil)
    }

    /// Removes a disconnected crew member and immediately reroutes orphaned directives with fresh full fuses.
    public mutating func removePlayer(playerId: String, nowHostMs: Int64) -> OverloadTransition? {
        guard !isFinished else { return nil }
        guard activePlayerIds.contains(playerId) else { return nil }

        activePlayerIds.removeAll { $0 == playerId }
        assignments.removeAll { $0.playerId == playerId }
        rebuildOwnershipIndex()

        if activePlayerIds.isEmpty {
            isFinished = true
            didWin = false
            directives.removeAll()
            lastEvent = makeEvent(
                kind: .reassigned,
                actorPlayerId: playerId,
                controlId: nil,
                pointsDelta: 0,
                message: "All crew disconnected"
            )
            version &+= 1
            return OverloadTransition(snapshot: currentSnapshot(), summary: currentSummary())
        }

        sectorGoal = OverloadRules.sectorGoal(playerCount: activePlayerIds.count)
        if sectorProgress >= sectorGoal {
            sectorProgress = max(0, sectorGoal - 1)
        }

        let effectiveNow = max(nowHostMs, startHostMs)
        directives.removeAll { $0.viewerPlayerId == playerId || $0.ownerPlayerId == playerId }
        populateMissingDirectives(issuedAtHostMs: effectiveNow)

        let departedName = statsById[playerId]?.displayName ?? "Crew member"
        lastEvent = makeEvent(
            kind: .reassigned,
            actorPlayerId: playerId,
            controlId: nil,
            pointsDelta: 0,
            message: "\(departedName) left · orders rerouted"
        )
        version &+= 1
        return OverloadTransition(snapshot: currentSnapshot(), summary: nil)
    }

    public func nextDirectiveDeadlineHostMs() -> Int64? {
        directives.map(\.deadlineHostMs).min()
    }

    /// Concludes an optional timed reactor shift once the clock reaches zero (victory if hull shields held).
    public mutating func finishByTimeLimit() -> OverloadTransition? {
        guard !isFinished else { return nil }
        isFinished = true
        didWin = shields > 0
        directives.removeAll()
        lastEvent = makeEvent(
            kind: .sectorCleared,
            actorPlayerId: nil,
            controlId: nil,
            pointsDelta: 0,
            message: didWin ? "Shift complete" : "Hull breached"
        )
        version &+= 1
        return OverloadTransition(snapshot: currentSnapshot(), summary: currentSummary())
    }

    // MARK: - Private Helpers

    private mutating func rebuildOwnershipIndex() {
        var map: [UInt8: String] = [:]
        for assignment in assignments {
            for cid in assignment.controlIds {
                map[cid] = assignment.playerId
            }
        }
        ownerByControlId = map
    }

    private mutating func populateMissingDirectives(issuedAtHostMs: Int64) {
        if isSoloSession {
            guard let soloId = activePlayerIds.first else { return }
            let desired = OverloadRules.desiredSoloDirectiveCount(
                difficulty: config.difficulty,
                totalFixes: totalFixes
            )
            while directives.count < desired {
                guard let dir = spawnDirective(forViewer: soloId, issuedAtHostMs: issuedAtHostMs) else {
                    break
                }
                directives.append(dir)
            }
            return
        }

        for viewerId in activePlayerIds {
            let hasDirective = directives.contains { $0.viewerPlayerId == viewerId }
            if !hasDirective, let dir = spawnDirective(forViewer: viewerId, issuedAtHostMs: issuedAtHostMs) {
                directives.append(dir)
            }
        }
    }

    private mutating func spawnDirective(
        forViewer viewerPlayerId: String,
        issuedAtHostMs: Int64
    ) -> OverloadDirective? {
        let busyControls = Set(directives.map(\.controlId))

        var teammateFree: [(ownerId: String, controlId: UInt8)] = []
        var ownFree: [(ownerId: String, controlId: UInt8)] = []
        var allControls: [(ownerId: String, controlId: UInt8)] = []

        for assignment in assignments {
            for cid in assignment.controlIds {
                let entry = (assignment.playerId, cid)
                allControls.append(entry)
                if !busyControls.contains(cid) {
                    if assignment.playerId == viewerPlayerId {
                        ownFree.append(entry)
                    } else {
                        teammateFree.append(entry)
                    }
                }
            }
        }

        let pool: [(ownerId: String, controlId: UInt8)]
        if !teammateFree.isEmpty && !ownFree.isEmpty {
            pool = rng.nextBool(probability: OverloadRules.teammateRoutingProbability)
                ? teammateFree
                : ownFree
        } else if !teammateFree.isEmpty {
            pool = teammateFree
        } else if !ownFree.isEmpty {
            pool = ownFree
        } else {
            pool = allControls
        }

        guard !pool.isEmpty else { return nil }
        let pick = pool[rng.nextInt(in: 0...(pool.count - 1))]
        let spec = OverloadCatalog.module(for: pick.controlId)
        let current = controlValues[pick.controlId] ?? 0
        let target = OverloadRules.nextTargetValue(for: spec.kind, currentValue: current, rng: &rng)
        let duration = OverloadRules.fuseDurationMs(
            sector: sector,
            difficulty: config.difficulty,
            isSolo: isSoloSession
        )

        let id = nextDirectiveId
        nextDirectiveId &+= 1
        return OverloadDirective(
            id: id,
            viewerPlayerId: viewerPlayerId,
            ownerPlayerId: pick.ownerId,
            controlId: pick.controlId,
            targetValue: target,
            issuedHostMs: issuedAtHostMs,
            deadlineHostMs: issuedAtHostMs &+ duration
        )
    }

    private mutating func makeEvent(
        kind: OverloadEventKind,
        actorPlayerId: String?,
        controlId: UInt8?,
        pointsDelta: Int,
        message: String
    ) -> OverloadEvent {
        let id = nextEventId
        nextEventId &+= 1
        return OverloadEvent(
            id: id,
            kind: kind,
            actorPlayerId: actorPlayerId,
            controlId: controlId,
            pointsDelta: pointsDelta,
            message: message
        )
    }
}

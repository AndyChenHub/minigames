import SwiftUI

/// Dedicated Create Room (Host) & Join Room (Client) local multiplayer lobby.
/// Follows the obsidian party-stage grammar with embedded character selection,
/// crisp room-code plaque, validated code/name entry, and soft-elevated actions.
public struct LobbyView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var p2p: P2PMultiplayerSession
    @ObservedObject var faceStore: FaceStore

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: LobbyField?
    @State private var roomCodeInput = ""
    @State private var showFaceStudio = false

    private enum LobbyField: Hashable {
        case roomCode
        case displayName
    }

    private let emojiChoices = ["⚡️", "🔥", "👑", "🚀", "🎯", "🦊", "👾", "🌟"]

    private var sanitizedRoomCode: String {
        let allowed = roomCodeInput.uppercased().unicodeScalars.filter { scalar in
            (scalar >= "A" && scalar <= "Z") || (scalar >= "0" && scalar <= "9")
        }
        return String(String.UnicodeScalarView(allowed).prefix(4))
    }

    private var canSubmitRoomCode: Bool {
        sanitizedRoomCode.count == 4 && p2p.phase != .connecting
    }

    public init(appState: AppState, p2p: P2PMultiplayerSession, faceStore: FaceStore) {
        self.appState = appState
        self.p2p = p2p
        self.faceStore = faceStore
    }

    private var navigationHeaderTitle: String {
        if p2p.role == .host {
            return "Create a room"
        }
        if p2p.role == .client && (p2p.phase == .inLobby || p2p.phase == .inMatch) {
            return "Party room"
        }
        return appState.lobbyEntryMode == .createRoom ? "Create a room" : "Join a room"
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                ConsoleBackdropView()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        switch p2p.phase {
                        case .idle:
                            if appState.lobbyEntryMode == .createRoom {
                                createRoomFallbackCard
                            } else {
                                joinNearbyCard
                            }
                        case .browsing, .connecting:
                            joinNearbyCard
                        case .inLobby, .inMatch:
                            activeRoomCodeCard
                            playersRosterCard
                            hostOrClientMatchSection
                        }

                        playerIdentityCard

                        if let err = p2p.errorMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(ArcadeTheme.gold)
                                Text(err)
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(ArcadeTheme.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 4)
                            }
                            .padding(12)
                            .background(Color(hex: 0x3D2812), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(ArcadeTheme.gold.opacity(0.45), lineWidth: 1)
                            )
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(navigationHeaderTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") {
                        if p2p.phase != .inMatch {
                            p2p.disconnect()
                        }
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(ArcadeTheme.textPrimary)
                    .accessibilityIdentifier("lobby.closeButton")
                }
            }
            .sheet(isPresented: $showFaceStudio) {
                FaceStudioView(faceStore: faceStore) {
                    p2p.refreshHostDeckAndSync()
                }
            }
            .onAppear {
                ensureSessionMatchesEntryMode()
            }
        }
        .preferredColorScheme(.dark)
    }

    private func ensureSessionMatchesEntryMode() {
        guard p2p.phase == .idle else { return }
        switch appState.lobbyEntryMode {
        case .createRoom:
            p2p.hostRoom()
        case .joinRoom:
            p2p.startBrowsing()
        }
    }

    // MARK: - Create Room Fallback

    private var createRoomFallbackCard: some View {
        Button {
            ArcadeFeedback.shared.playButtonTap()
            p2p.hostRoom()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 17, weight: .bold))
                Text("Start hosting room")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
            }
            .foregroundStyle(ArcadeTheme.stageInk)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
        }
        .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 14))
        .accessibilityIdentifier("lobby.hostRoomButton")
    }

    // MARK: - Join a Room (Primary on top so code entry & nearby scanner are immediately visible)

    private var joinNearbyCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(ArcadeTheme.sky)
                    .scaleEffect(0.9)
                Text(p2p.statusBanner ?? "Looking for nearby rooms…")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                    .lineLimit(2)
                Spacer(minLength: 6)
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    p2p.startBrowsing()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ArcadeTheme.sky)
                        .frame(width: 34, height: 34)
                        .background(ArcadeTheme.sky.opacity(0.16), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(p2p.phase == .connecting)
                .accessibilityLabel("Refresh nearby rooms")
                .accessibilityIdentifier("lobby.refreshScanButton")
            }

            HStack(spacing: 10) {
                TextField("4-letter code", text: $roomCodeInput)
                    .focused($focusedField, equals: .roomCode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .submitLabel(.join)
                    .onChange(of: roomCodeInput) { _, newValue in
                        let cleaned = String(
                            String.UnicodeScalarView(
                                newValue.uppercased().unicodeScalars.filter { scalar in
                                    (scalar >= "A" && scalar <= "Z") || (scalar >= "0" && scalar <= "9")
                                }
                            ).prefix(4)
                        )
                        if cleaned != newValue {
                            roomCodeInput = cleaned
                        }
                    }
                    .onSubmit {
                        guard canSubmitRoomCode else { return }
                        focusedField = nil
                        ArcadeFeedback.shared.playButtonTap()
                        p2p.tryJoinByCode(sanitizedRoomCode)
                    }
                    .font(.system(size: 17, weight: .black, design: .monospaced))
                    .tracking(2.0)
                    .foregroundStyle(ArcadeTheme.textPrimary)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 46)
                    .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(
                                focusedField == .roomCode ? ArcadeTheme.sky.opacity(0.75) : ArcadeTheme.cardBorder,
                                lineWidth: 1.1
                            )
                    )
                    .accessibilityIdentifier("lobby.roomCodeField")

                Button {
                    focusedField = nil
                    ArcadeFeedback.shared.playButtonTap()
                    p2p.tryJoinByCode(sanitizedRoomCode)
                } label: {
                    Group {
                        if p2p.phase == .connecting {
                            ProgressView()
                                .controlSize(.small)
                                .tint(ArcadeTheme.stageInk)
                        } else {
                            Text("Join")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                        }
                    }
                    .foregroundStyle(ArcadeTheme.stageInk)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 46)
                }
                .buttonStyle(StageActionButtonStyle(variant: .tintedAccent(ArcadeTheme.sky), cornerRadius: 13))
                .disabled(!canSubmitRoomCode)
                .opacity(canSubmitRoomCode ? 1.0 : 0.45)
                .accessibilityIdentifier("lobby.joinByCodeButton")
            }

            if !sanitizedRoomCode.isEmpty && sanitizedRoomCode.count < 4 {
                Text("Enter all 4 characters of your friend's room code.")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textTertiary)
            } else if p2p.phase == .connecting {
                HStack(spacing: 8) {
                    Text("Connecting to room \(p2p.roomCode)…")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(ArcadeTheme.sky)
                    Spacer()
                    Button("Cancel") {
                        ArcadeFeedback.shared.playButtonTap()
                        p2p.startBrowsing()
                    }
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
            }

            Rectangle()
                .fill(ArcadeTheme.cardBorder)
                .frame(height: 1)

            HStack {
                Text("Nearby rooms")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                Spacer()
                if !p2p.nearbyRooms.isEmpty {
                    Text("\(p2p.nearbyRooms.count) found")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.mint)
                }
            }

            if p2p.nearbyRooms.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No rooms on your network yet")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                    Text("Ask a friend nearby to tap Create a room on Wi-Fi or Bluetooth, or type their 4-letter code above.")
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textSecondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            } else {
                ForEach(p2p.nearbyRooms) { room in
                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        p2p.joinRoom(room)
                    } label: {
                        HStack(spacing: 12) {
                            Text(room.roomCode)
                                .font(.system(size: 16, weight: .black, design: .monospaced))
                                .tracking(1.2)
                                .foregroundStyle(ArcadeTheme.inkOnGold)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(ArcadeTheme.gold, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(room.hostName.isEmpty ? "Host" : room.hostName)'s room")
                                    .font(.system(size: 14.5, weight: .heavy, design: .rounded))
                                    .foregroundStyle(ArcadeTheme.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Text("\(MinigameCatalog.definition(for: room.gameId).shortTitle), \(room.playerCount) player\(room.playerCount == 1 ? "" : "s")")
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(ArcadeTheme.textSecondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            Spacer(minLength: 6)
                            Image(systemName: "arrow.right.circle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(ArcadeTheme.mint)
                        }
                        .padding(11)
                        .frame(minHeight: 54)
                        .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(ArcadeTheme.cardBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(CartridgePressStyle(depth: 1.5))
                    .disabled(p2p.phase == .connecting)
                }
            }
        }
        .padding(16)
        .consolePanel(cornerRadius: 22, fill: ArcadeTheme.surfaceRaised, borderColor: ArcadeTheme.sky.opacity(0.36))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lobby.joinNearbyCard")
    }

    // MARK: - Active Room Code Plaque

    private var activeRoomCodeCard: some View {
        let accent = p2p.role == .host ? ArcadeTheme.gold : ArcadeTheme.mint

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(p2p.role == .host ? "Share room code" : "Connected to room")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)

                Text(p2p.roomCode)
                    .font(.system(size: 32, weight: .black, design: .monospaced))
                    .tracking(6)
                    .foregroundStyle(ArcadeTheme.textPrimary)
                    .padding(.leading, 12)
                    .padding(.trailing, 6)
                    .padding(.vertical, 6)
                    .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(accent.opacity(0.35), lineWidth: 1.1)
                    )
                    .accessibilityIdentifier("lobby.roomCodeText")
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 8) {
                if p2p.role == .client {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(p2p.clockSyncState.isSynced ? ArcadeTheme.mint : ArcadeTheme.gold)
                            .frame(width: 7, height: 7)
                        Text(p2p.clockSyncState.isSynced ? "\(p2p.clockSyncState.bestRttMs) ms" : "Syncing…")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(ArcadeTheme.textPrimary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(ArcadeTheme.surfaceWell, in: Capsule())
                }

                Button(role: .destructive) {
                    p2p.disconnect()
                    dismiss()
                } label: {
                    Text(p2p.role == .host ? "Close room" : "Leave room")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: 0xFF8C82))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 9)
                        .background(ArcadeTheme.coral.opacity(0.14), in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("lobby.leaveRoomButton")
            }
        }
        .padding(16)
        .consolePanel(cornerRadius: 22, fill: ArcadeTheme.surfaceRaised, borderColor: accent.opacity(0.42))
    }

    // MARK: - Connected Players Roster

    private var playersRosterCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Players")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                Text("\(p2p.players.count) of \(P2PMultiplayerSession.maxPlayers)")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.textTertiary)
                Spacer()
                if p2p.role == .host && p2p.selectedGame == .wanted {
                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        showFaceStudio = true
                    } label: {
                        Label("Faces (\(faceStore.activeLocalDeck.count))", systemImage: "face.smiling")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(ArcadeTheme.gold)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(spacing: 7) {
                ForEach(p2p.players) { player in
                    let shownName = player.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "Player"
                        : player.displayName
                    HStack(spacing: 10) {
                        Image(uiImage: CharacterPortraitCache.portrait(for: player.character))
                            .resizable()
                            .scaledToFit()
                            .frame(width: 34, height: 34)
                            .padding(2)
                            .background(player.character.primaryColor.opacity(0.22), in: Circle())
                            .overlay(Circle().stroke(player.character.primaryColor, lineWidth: 1.6))

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(shownName)
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(ArcadeTheme.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                if player.isHost {
                                    Text("Host")
                                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                                        .foregroundStyle(ArcadeTheme.inkOnGold)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(ArcadeTheme.gold, in: Capsule())
                                }
                            }
                            Text(player.character.displayName)
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(player.character.primaryColor)
                        }

                        Spacer(minLength: 6)

                        let isSynced = (p2p.selectedGame != .wanted) || p2p.syncedPlayerIds.contains(player.id)
                        HStack(spacing: 4) {
                            Image(systemName: isSynced ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
                                .font(.system(size: 12, weight: .bold))
                            Text(isSynced ? "Ready" : "Syncing")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(isSynced ? ArcadeTheme.mint : ArcadeTheme.gold)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
            }
        }
        .padding(15)
        .consolePanel(cornerRadius: 21, fill: ArcadeTheme.surfaceRaised)
    }

    // MARK: - Game Picker & Settings (Host) or Waiting Plaque (Client)

    @ViewBuilder
    private var hostOrClientMatchSection: some View {
        if p2p.role == .host {
            let def = MinigameCatalog.definition(for: p2p.selectedGame)
            let gameColor = Color(hex: def.primaryHex)

            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("Game")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                    Spacer()
                    Text(def.category.displayTitle)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(gameColor)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(MinigameCatalog.all) { item in
                            let isSelected = (p2p.selectedGame == item.id)
                            let pillAccent = Color(hex: item.primaryHex)
                            let useLightInk = ArcadeTheme.prefersLightInk(onHex: item.primaryHex)
                            let selectedBg = useLightInk ? Color(hex: item.secondaryHex) : pillAccent
                            let selectedFg: Color = useLightInk ? .white : ArcadeTheme.stageInk
                            Button {
                                ArcadeFeedback.shared.playButtonTap()
                                p2p.selectedGame = item.id
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: item.systemImage)
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(isSelected ? selectedFg : pillAccent)
                                    Text(item.shortTitle)
                                        .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(isSelected ? selectedFg : ArcadeTheme.textPrimary)
                                .padding(.horizontal, 13)
                                .frame(minHeight: 44)
                                .background(
                                    isSelected ? selectedBg : ArcadeTheme.surfaceWell,
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().strokeBorder(
                                        isSelected ? Color.white.opacity(0.40) : ArcadeTheme.cardBorder,
                                        lineWidth: 1
                                    )
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                            .accessibilityIdentifier("lobby.gamePill.\(item.id.rawValue)")
                        }
                    }
                }
                .accessibilityIdentifier("lobby.gamePicker")

                matchSettingsRows(for: def)

                Text(def.summary)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .padding(15)
            .consolePanel(cornerRadius: 21, fill: ArcadeTheme.surfaceRaised, borderColor: gameColor.opacity(0.32))

            Button {
                guard !appState.isTransitioningToMatch else { return }
                focusedField = nil
                ArcadeFeedback.shared.playButtonTap()
                appState.launchHostMultiplayerGame()
            } label: {
                let countSuffix = p2p.players.count > 1 ? " (\(p2p.players.count) players)" : ""
                HStack(spacing: 9) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 15, weight: .black))
                    Text("Start \(def.shortTitle)\(countSuffix)")
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
                .font(.system(size: 16.5, weight: .bold, design: .rounded))
                .foregroundStyle(ArcadeTheme.stageInk)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 54)
            }
            .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 15))
            .disabled(appState.isTransitioningToMatch)
            .opacity(appState.isTransitioningToMatch ? 0.65 : 1.0)
            .accessibilityIdentifier("lobby.startMatchButton")
        } else {
            let def = MinigameCatalog.definition(for: p2p.selectedGame)
            VStack(spacing: 8) {
                ProgressView().tint(ArcadeTheme.gold)
                Text("Waiting for host to start \(def.shortTitle)")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                Text(clientGameSummary(for: p2p.selectedGame))
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(20)
            .consolePanel(cornerRadius: 21, fill: ArcadeTheme.surfaceRaised)
        }
    }

    @ViewBuilder
    private func matchSettingsRows(for def: MinigameDefinition) -> some View {
        switch p2p.selectedGame {
        case .wanted:
            settingRow("Rounds") {
                Picker("Rounds", selection: $p2p.matchConfig.totalRounds) {
                    Text("5").tag(5)
                    Text("10").tag(10)
                    Text("15").tag(15)
                }
                .pickerStyle(.segmented)
                .frame(width: 156)
            }
            settingRow("Starting level") {
                Picker("Starting level", selection: $p2p.matchConfig.startingLevel) {
                    Text("Lv.1").tag(1)
                    Text("Lv.3").tag(3)
                    Text("Lv.6").tag(6)
                }
                .pickerStyle(.segmented)
                .frame(width: 156)
            }

        case .timber:
            settingRow("Target chops") {
                Picker("Target chops", selection: $p2p.timberConfig.targetChops) {
                    Text("40").tag(40)
                    Text("60").tag(60)
                    Text("100").tag(100)
                }
                .pickerStyle(.segmented)
                .frame(width: 156)
            }
            settingRow("Time limit") {
                Picker("Time limit", selection: $p2p.timberConfig.durationSeconds) {
                    Text("30s").tag(30.0)
                    Text("45s").tag(45.0)
                    Text("60s").tag(60.0)
                }
                .pickerStyle(.segmented)
                .frame(width: 156)
            }

        case .mathletics:
            settingRow("Difficulty") {
                Picker("Math level", selection: $p2p.mathleticsConfig.level) {
                    Text("Lv.1").tag(1)
                    Text("Lv.2").tag(2)
                    Text("Lv.3").tag(3)
                }
                .pickerStyle(.segmented)
                .frame(width: 156)
            }

        case .speedMatch, .memoryMatrix, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow,
             .lowToHigh, .headCount, .triangleMath, .connectMaze, .numberCruncher, .timeLapse:
            let usesLives = p2p.brainConfig.resolvedUsesLives(for: p2p.selectedGame)
            settingRow("Difficulty") {
                Picker("Difficulty", selection: $p2p.brainConfig.difficulty) {
                    Text("Normal").tag(1)
                    Text("Hard").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(width: 156)
            }

            settingRow("Mode") {
                Picker("Mode", selection: Binding(
                    get: { p2p.brainConfig.resolvedUsesLives(for: p2p.selectedGame) },
                    set: { p2p.brainConfig.useLivesMode = $0 }
                )) {
                    Text("Timed").tag(false)
                    Text("3 lives").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 156)
            }

            if usesLives {
                settingRow("Format") {
                    HStack(spacing: 5) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(ArcadeTheme.stampRed)
                        Text("\(p2p.brainConfig.resolvedMaxLives(for: p2p.selectedGame)) lives, no timer")
                            .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                            .foregroundStyle(ArcadeTheme.textPrimary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(ArcadeTheme.surfaceWell, in: Capsule())
                }
            } else {
                settingRow("Time limit") {
                    Picker("Time limit", selection: $p2p.brainConfig.durationSeconds) {
                        Text("45s").tag(45.0)
                        Text("60s").tag(60.0)
                        Text("90s").tag(90.0)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 156)
                }
            }
        }
    }

    private func settingRow<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(ArcadeTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 8)
            control()
        }
    }

    // MARK: - Player Identity Card (Single-level panel, no nested card borders)

    private var playerIdentityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your profile")
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .foregroundStyle(ArcadeTheme.textPrimary)

            HStack(spacing: 10) {
                Menu {
                    ForEach(emojiChoices, id: \.self) { emoji in
                        Button(emoji) {
                            p2p.localBadgeEmoji = emoji
                        }
                    }
                } label: {
                    Text(p2p.localBadgeEmoji)
                        .font(.system(size: 22))
                        .frame(width: 46, height: 46)
                        .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(ArcadeTheme.cardBorder, lineWidth: 1)
                        )
                }
                .accessibilityLabel("Choose player badge")

                TextField("Your name", text: $p2p.localDisplayName)
                    .focused($focusedField, equals: .displayName)
                    .submitLabel(.done)
                    .onChange(of: p2p.localDisplayName) { _, newValue in
                        if newValue.count > 24 {
                            p2p.localDisplayName = String(newValue.prefix(24))
                        }
                    }
                    .onSubmit {
                        focusedField = nil
                    }
                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                    .padding(.horizontal, 13)
                    .frame(minHeight: 46)
                    .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                focusedField == .displayName ? ArcadeTheme.gold.opacity(0.65) : ArcadeTheme.cardBorder,
                                lineWidth: 1.1
                            )
                    )
            }

            CharacterPickerStrip(selected: $p2p.localCharacter, title: "Character", isEmbedded: true)
        }
        .padding(15)
        .consolePanel(cornerRadius: 21, fill: ArcadeTheme.surfaceRaised)
    }

    private func clientGameSummary(for game: MinigameID) -> String {
        switch game {
        case .wanted:
            return "\(p2p.matchConfig.totalRounds) escalating rounds starting at level \(p2p.matchConfig.startingLevel)."
        case .timber:
            return "First to \(p2p.timberConfig.targetChops) chops within \(Int(p2p.timberConfig.durationSeconds)) seconds."
        case .mathletics:
            return "60-second mental math race at level \(p2p.mathleticsConfig.level)."
        case .speedMatch, .memoryMatrix, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow,
             .lowToHigh, .headCount, .triangleMath, .connectMaze, .numberCruncher, .timeLapse:
            let diff = p2p.brainConfig.difficulty >= 2 ? "Hard" : "Normal"
            if p2p.brainConfig.resolvedUsesLives(for: game) {
                return "\(p2p.brainConfig.resolvedMaxLives(for: game)) lives, no timer, \(diff.lowercased()) difficulty. Everyone plays the same board."
            }
            return "\(Int(p2p.brainConfig.durationSeconds)) seconds, \(diff.lowercased()) difficulty. Everyone plays the same board."
        }
    }
}

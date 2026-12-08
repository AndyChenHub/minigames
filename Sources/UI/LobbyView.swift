import SwiftUI

/// Dedicated Create Room (Host) & Join Room (Client) Multiplayer Lobby.
/// Enters directly into either Create a Room or Join a Room based on `appState.lobbyEntryMode`.
public struct LobbyView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var p2p: P2PMultiplayerSession
    @ObservedObject var faceStore: FaceStore

    @Environment(\.dismiss) private var dismiss
    @State private var roomCodeInput = ""
    @State private var showFaceStudio = false

    private let emojiChoices = ["⚡️", "🔥", "👑", "🚀", "🎯", "🦊", "👾", "🌟"]

    public init(appState: AppState, p2p: P2PMultiplayerSession, faceStore: FaceStore) {
        self.appState = appState
        self.p2p = p2p
        self.faceStore = faceStore
    }

    private var navigationHeaderTitle: String {
        if p2p.role == .host {
            return "Create a Room"
        }
        if p2p.role == .client && (p2p.phase == .inLobby || p2p.phase == .inMatch) {
            return "Joined Room"
        }
        return appState.lobbyEntryMode == .createRoom ? "Create a Room" : "Join a Room"
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                ArcadeTheme.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        playerIdentityCard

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
                            activeLobbyCard
                        }

                        if let err = p2p.errorMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                Text(err)
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                Spacer()
                            }
                            .padding(12)
                            .background(Color.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                    .padding(18)
                }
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

    // MARK: - Player Identity (Live-Editable Name & Character in Both Create & Join)

    private var playerIdentityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("YOUR PLAYER PROFILE")
                .font(.system(size: 11, weight: .black, design: .rounded))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.55))

            HStack(spacing: 12) {
                Menu {
                    ForEach(emojiChoices, id: \.self) { emoji in
                        Button(emoji) {
                            p2p.localBadgeEmoji = emoji
                        }
                    }
                } label: {
                    Text(p2p.localBadgeEmoji)
                        .font(.system(size: 24))
                        .frame(width: 44, height: 44)
                        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                TextField("Your Name", text: $p2p.localDisplayName)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            CharacterPickerStrip(selected: $p2p.localCharacter, title: "CHARACTER")
        }
        .padding(14)
        .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(ArcadeTheme.cardBorder, lineWidth: 1))
    }

    // MARK: - Create Room Fallback (if user closed room and wants to reopen immediately)

    private var createRoomFallbackCard: some View {
        Button {
            ArcadeFeedback.shared.playButtonTap()
            p2p.hostRoom()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 20, weight: .black))
                Text("Start Hosting Room")
                    .font(.system(size: 17, weight: .black, design: .rounded))
            }
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(ArcadeTheme.goldButtonGradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .accessibilityIdentifier("lobby.hostRoomButton")
    }

    // MARK: - Join a Room (Browse Nearby Wi-Fi / Enter 4-Letter Code)

    private var joinNearbyCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                ProgressView().tint(ArcadeTheme.sky)
                Text(p2p.statusBanner ?? "Scanning nearby Wi-Fi & Bluetooth...")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Spacer(minLength: 6)
                Button {
                    p2p.startBrowsing()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(ArcadeTheme.sky)
                        .frame(width: 32, height: 32)
                        .background(ArcadeTheme.sky.opacity(0.16), in: Circle())
                }
                .accessibilityIdentifier("lobby.refreshScanButton")
            }

            HStack(spacing: 10) {
                TextField("Room Code (e.g. K7M2)", text: $roomCodeInput)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.system(size: 16, weight: .black, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityIdentifier("lobby.roomCodeField")

                Button("Join") {
                    ArcadeFeedback.shared.playButtonTap()
                    p2p.tryJoinByCode(roomCodeInput)
                }
                .font(.system(size: 15, weight: .black, design: .rounded))
                .foregroundStyle(.black)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(ArcadeTheme.sky, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .disabled(roomCodeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("lobby.joinByCodeButton")
            }

            Divider().background(Color.white.opacity(0.15))

            Text("NEARBY ROOMS (\(p2p.nearbyRooms.count))")
                .font(.system(size: 11, weight: .black, design: .rounded))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.55))

            if p2p.nearbyRooms.isEmpty {
                Text("Ask a friend to tap Create a Room on nearby Wi-Fi or Bluetooth. Their room will appear here automatically within 1–2 seconds.")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.vertical, 8)
            } else {
                ForEach(p2p.nearbyRooms) { room in
                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        p2p.joinRoom(room)
                    } label: {
                        HStack {
                            Text(room.roomCode)
                                .font(.system(size: 18, weight: .black, design: .monospaced))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(ArcadeTheme.gold, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(room.hostName)'s Room")
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                Text("\(MinigameCatalog.definition(for: room.gameId).title) • \(room.playerCount) player\(room.playerCount == 1 ? "" : "s")")
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.65))
                            }
                            Spacer()
                            Image(systemName: "arrow.right.circle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(ArcadeTheme.mint)
                        }
                        .padding(12)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
        }
        .padding(16)
        .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(ArcadeTheme.sky.opacity(0.38), lineWidth: 1.5))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lobby.joinNearbyCard")
    }

    // MARK: - Active Room Lobby (Host or Connected Client)

    private var activeLobbyCard: some View {
        VStack(spacing: 14) {
            // Room Code Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(p2p.role == .host ? "HOSTING ROOM • SHARE CODE" : "CONNECTED TO ROOM")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .tracking(1.4)
                        .foregroundStyle(p2p.role == .host ? ArcadeTheme.gold : ArcadeTheme.mint)
                    Text(p2p.roomCode)
                        .font(.system(size: 32, weight: .black, design: .monospaced))
                        .foregroundStyle(.white)
                        .accessibilityIdentifier("lobby.roomCodeText")
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 6) {
                    if p2p.role == .client {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(p2p.clockSyncState.isSynced ? ArcadeTheme.mint : .orange)
                                .frame(width: 8, height: 8)
                            Text(p2p.clockSyncState.isSynced ? "\(p2p.clockSyncState.bestRttMs)ms RTT" : "Syncing...")
                                .font(.system(size: 12, weight: .black, design: .monospaced))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.10), in: Capsule())
                    }

                    Button(p2p.role == .host ? "Close Room" : "Leave Room", role: .destructive) {
                        p2p.disconnect()
                        dismiss()
                    }
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .accessibilityIdentifier("lobby.leaveRoomButton")
                }
            }
            .padding(14)
            .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke((p2p.role == .host ? ArcadeTheme.gold : ArcadeTheme.mint).opacity(0.45), lineWidth: 1.5))

            // Players Roster with Playable Character Avatars
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("PLAYERS (\(p2p.players.count)/\(P2PMultiplayerSession.maxPlayers))")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .tracking(1.4)
                        .foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    if p2p.role == .host && p2p.selectedGame == .wanted {
                        Button {
                            showFaceStudio = true
                        } label: {
                            Label("Edit Faces (\(faceStore.activeLocalDeck.count))", systemImage: "face.smiling")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(ArcadeTheme.gold)
                        }
                    }
                }

                ForEach(p2p.players) { player in
                    HStack(spacing: 10) {
                        Image(uiImage: CharacterPortraitCache.portrait(for: player.character))
                            .resizable()
                            .scaledToFit()
                            .frame(width: 34, height: 34)
                            .padding(2)
                            .background(player.character.primaryColor.opacity(0.24), in: Circle())
                            .overlay(Circle().stroke(player.character.primaryColor, lineWidth: 1.5))

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(player.displayName)
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                if player.isHost {
                                    Text("HOST")
                                        .font(.system(size: 9, weight: .black, design: .rounded))
                                        .foregroundStyle(.black)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(ArcadeTheme.gold, in: Capsule())
                                }
                            }
                            Text(player.character.displayName)
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(player.character.primaryColor)
                        }
                        Spacer(minLength: 6)
                        let isSynced = (p2p.selectedGame != .wanted) || p2p.syncedPlayerIds.contains(player.id)
                        Label(isSynced ? "Ready" : "Syncing...", systemImage: isSynced ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(isSynced ? ArcadeTheme.mint : .orange)
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
            }
            .padding(14)
            .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(ArcadeTheme.cardBorder, lineWidth: 1))

            // Host Match Config Controls
            if p2p.role == .host {
                VStack(alignment: .leading, spacing: 12) {
                    Text("CHOOSE MINIGAME")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .tracking(1.4)
                        .foregroundStyle(.white.opacity(0.6))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(MinigameCatalog.all) { def in
                                let isSelected = (p2p.selectedGame == def.id)
                                Button {
                                    ArcadeFeedback.shared.playButtonTap()
                                    p2p.selectedGame = def.id
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: def.systemImage)
                                            .font(.system(size: 12, weight: .bold))
                                        Text(def.shortTitle)
                                            .font(.system(size: 12, weight: .black, design: .rounded))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(isSelected ? .black : .white)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 8)
                                    .background(
                                        isSelected ? AnyShapeStyle(ArcadeTheme.gold) : AnyShapeStyle(Color.white.opacity(0.10)),
                                        in: Capsule()
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("lobby.gamePill.\(def.id.rawValue)")
                            }
                        }
                    }
                    .accessibilityIdentifier("lobby.gamePicker")

                    switch p2p.selectedGame {
                    case .wanted:
                        HStack {
                            Text("Rounds")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Spacer(minLength: 8)
                            Picker("Rounds", selection: $p2p.matchConfig.totalRounds) {
                                Text("5").tag(5)
                                Text("10").tag(10)
                                Text("15").tag(15)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 156)
                        }

                        HStack {
                            Text("Starting Level")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Spacer(minLength: 8)
                            Picker("Starting Level", selection: $p2p.matchConfig.startingLevel) {
                                Text("Lv.1").tag(1)
                                Text("Lv.3").tag(3)
                                Text("Lv.6").tag(6)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 156)
                        }

                    case .timber:
                        HStack {
                            Text("Target Chops")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Spacer(minLength: 8)
                            Picker("Target Chops", selection: $p2p.timberConfig.targetChops) {
                                Text("40").tag(40)
                                Text("60").tag(60)
                                Text("100").tag(100)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 156)
                        }

                        HStack {
                            Text("Time Limit")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Spacer(minLength: 8)
                            Picker("Time Limit", selection: $p2p.timberConfig.durationSeconds) {
                                Text("30s").tag(30.0)
                                Text("45s").tag(45.0)
                                Text("60s").tag(60.0)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 156)
                        }

                    case .mathletics:
                        HStack {
                            Text("Math Level")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Spacer(minLength: 8)
                            Picker("Math Level", selection: $p2p.mathleticsConfig.level) {
                                Text("Lv.1").tag(1)
                                Text("Lv.2").tag(2)
                                Text("Lv.3").tag(3)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 156)
                        }

                        HStack(spacing: 10) {
                            Image(systemName: "number.square.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(ArcadeTheme.sky)
                            Text("60-second mental math race! Only joined players appear on the track — no CPU bots.")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.78))
                        }
                        .padding(10)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    case .speedMatch, .memoryMatrix, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow,
                         .lowToHigh, .headCount, .triangleMath, .connectMaze, .numberCruncher, .timeLapse:
                        let def = MinigameCatalog.definition(for: p2p.selectedGame)
                        HStack {
                            Text("Difficulty")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Spacer(minLength: 8)
                            Picker("Difficulty", selection: $p2p.brainConfig.difficulty) {
                                Text("Normal").tag(1)
                                Text("Hard").tag(2)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 156)
                        }

                        if p2p.selectedGame.usesLives {
                            HStack {
                                Text("Format")
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                HStack(spacing: 4) {
                                    Image(systemName: "heart.fill")
                                        .font(.system(size: 11, weight: .black))
                                        .foregroundStyle(Color(red: 0.94, green: 0.28, blue: 0.34))
                                    Text("\(p2p.selectedGame.defaultLivesCount) Lives • No Timer")
                                        .font(.system(size: 12, weight: .black, design: .rounded))
                                        .foregroundStyle(.white.opacity(0.92))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.10), in: Capsule())
                            }
                        } else {
                            HStack {
                                Text("Time Limit")
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                Spacer(minLength: 8)
                                Picker("Time Limit", selection: $p2p.brainConfig.durationSeconds) {
                                    Text("45s").tag(45.0)
                                    Text("60s").tag(60.0)
                                    Text("90s").tag(90.0)
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 156)
                            }
                        }

                        HStack(spacing: 10) {
                            Image(systemName: def.systemImage)
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(Color(hex: def.primaryHex))
                            Text("\(def.category.displayTitle) • \(def.summary)")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.78))
                        }
                        .padding(10)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(14)
                .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(ArcadeTheme.cardBorder, lineWidth: 1))

                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    appState.launchHostMultiplayerGame()
                } label: {
                    let gameTitle = MinigameCatalog.definition(for: p2p.selectedGame).title
                    HStack(spacing: 10) {
                        Image(systemName: "play.fill")
                        Text(p2p.players.count > 1 ? "START \(gameTitle) (\(p2p.players.count) PLAYERS)" : "START \(gameTitle)")
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                    }
                    .font(.system(size: 17, weight: .black, design: .rounded))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(ArcadeTheme.goldButtonGradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .accessibilityIdentifier("lobby.startMatchButton")
            } else {
                let def = MinigameCatalog.definition(for: p2p.selectedGame)
                VStack(spacing: 6) {
                    ProgressView().tint(ArcadeTheme.gold)
                    Text("Waiting for host to launch \(def.title)...")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                    Text(clientGameSummary(for: p2p.selectedGame))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.60))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(18)
                .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
    }

    private func clientGameSummary(for game: MinigameID) -> String {
        switch game {
        case .wanted:
            return "\(p2p.matchConfig.totalRounds) escalating rounds starting at Lv.\(p2p.matchConfig.startingLevel)"
        case .timber:
            return "First to \(p2p.timberConfig.targetChops) chops • \(Int(p2p.timberConfig.durationSeconds))s cap"
        case .mathletics:
            return "60s live mental math sprint • Level \(p2p.mathleticsConfig.level) • Only joined players"
        case .speedMatch, .memoryMatrix, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow,
             .lowToHigh, .headCount, .triangleMath, .connectMaze, .numberCruncher, .timeLapse:
            let def = MinigameCatalog.definition(for: game)
            let diff = p2p.brainConfig.difficulty >= 2 ? "Hard" : "Normal"
            if game.usesLives {
                return "\(game.defaultLivesCount) Lives • No Timer • \(diff) • \(def.subtitle) • Same seed for all players"
            }
            return "\(Int(p2p.brainConfig.durationSeconds))s \(diff) • \(def.subtitle) • Same seed for all players"
        }
    }
}

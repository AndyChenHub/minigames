import SwiftUI
import UIKit

/// Dedicated Create Room (Host) & Join Room (Client) local multiplayer lobby.
/// Follows the obsidian party-stage grammar with split-flap room code plaque,
/// category-filtered game picker, validated code/name entry, and safe host room-close guard.
public struct LobbyView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var p2p: P2PMultiplayerSession
    @ObservedObject var faceStore: FaceStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @ScaledMetric(relativeTo: .subheadline) private var sectionHeadingSize: CGFloat = 14.5
    @ScaledMetric(relativeTo: .footnote) private var bodyCopySize: CGFloat = 12.5
    @ScaledMetric(relativeTo: .caption) private var captionSize: CGFloat = 11.5

    @FocusState private var focusedField: LobbyField?
    @State private var roomCodeInput = ""
    @State private var showFaceStudio = false
    @State private var showCloseRoomConfirm = false
    @State private var pendingHostConfirmAction: HostDisconnectAction = .dismissLobby
    @State private var selectedCategory: MinigameCategory = .arcade
    @State private var didCopyRoomCode = false
    @State private var copyFeedbackCount = 0
    @State private var copyResetTask: Task<Void, Never>?

    private enum HostDisconnectAction {
        case dismissLobby
        case switchToJoin
    }

    private enum LobbyField: Hashable {
        case roomCode
        case displayName
    }

    private var isHostModeSelected: Bool {
        if p2p.role == .host { return true }
        if p2p.role == .client { return false }
        return appState.lobbyEntryMode == .createRoom
    }

    private var sanitizedRoomCode: String {
        let allowed = roomCodeInput.uppercased().unicodeScalars.filter { scalar in
            (scalar >= "A" && scalar <= "Z") || (scalar >= "0" && scalar <= "9")
        }
        return String(String.UnicodeScalarView(allowed).prefix(4))
    }

    private var canSubmitRoomCode: Bool {
        sanitizedRoomCode.count == 4 && p2p.phase != .connecting
    }

    private var shouldConfirmHostDisconnect: Bool {
        p2p.role == .host && p2p.phase == .inLobby && p2p.players.count >= 2
    }

    private var spelledRoomCode: AttributedString {
        var text = AttributedString(p2p.roomCode)
        text.accessibilitySpeechSpellsOutCharacters = true
        return text
    }

    public init(appState: AppState, p2p: P2PMultiplayerSession, faceStore: FaceStore) {
        self.appState = appState
        self.p2p = p2p
        self.faceStore = faceStore
        let initialCategory = MinigameCatalog.definition(for: p2p.selectedGame).category
        self._selectedCategory = State(initialValue: initialCategory)
    }

    private var navigationHeaderTitle: String {
        if p2p.role == .client && (p2p.phase == .inLobby || p2p.phase == .inMatch) {
            return "Party room"
        }
        return "Multiplayer lobby"
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                ConsoleBackdropView()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        if p2p.phase != .inMatch {
                            lobbyModeSwitcher
                        }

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
                                    .accessibilityHidden(true)
                                Text(err)
                                    .font(.system(size: min(bodyCopySize, 16), weight: .semibold))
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
                    .frame(maxWidth: horizontalSizeClass == .regular ? 720 : .infinity)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(navigationHeaderTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        requestCloseLobby()
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(ArcadeTheme.gold)
                    .accessibilityIdentifier("lobby.closeButton")
                }
            }
            .interactiveDismissDisabled(shouldConfirmHostDisconnect)
            .confirmationDialog(
                "Close room for \(p2p.players.count) players?",
                isPresented: $showCloseRoomConfirm,
                titleVisibility: .visible
            ) {
                Button(
                    pendingHostConfirmAction == .switchToJoin ? "Close room & join another" : "Close room",
                    role: .destructive
                ) {
                    switch pendingHostConfirmAction {
                    case .dismissLobby:
                        p2p.disconnect()
                        dismiss()
                    case .switchToJoin:
                        appState.switchLobbyMode(to: .joinRoom)
                    }
                }
                Button("Stay in room", role: .cancel) {}
            } message: {
                Text("Closing the lobby disconnects everyone currently joined on code \(p2p.roomCode).")
            }
            .sheet(isPresented: $showFaceStudio) {
                FaceStudioView(faceStore: faceStore) {
                    p2p.refreshHostDeckAndSync()
                }
            }
            .onAppear {
                selectedCategory = MinigameCatalog.definition(for: p2p.selectedGame).category
                ensureSessionMatchesEntryMode()
            }
            .onDisappear {
                copyResetTask?.cancel()
                copyResetTask = nil
            }
            .onChange(of: p2p.selectedGame) { _, newGame in
                let cat = MinigameCatalog.definition(for: newGame).category
                if selectedCategory != cat {
                    selectedCategory = cat
                }
            }
            .onChange(of: p2p.errorMessage) { _, err in
                if let err, !err.isEmpty, !ArcadeTheme.isUITestQuiesce {
                    AccessibilityNotification.Announcement(err).post()
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func requestCloseLobby() {
        if shouldConfirmHostDisconnect {
            pendingHostConfirmAction = .dismissLobby
            showCloseRoomConfirm = true
            return
        }
        if p2p.phase != .inMatch {
            p2p.disconnect()
        }
        dismiss()
    }

    private func requestSwitchLobbyMode(to mode: LobbyEntryMode) {
        focusedField = nil
        switch mode {
        case .createRoom:
            guard !isHostModeSelected || p2p.phase == .idle else { return }
            ArcadeFeedback.shared.playButtonTap()
            appState.switchLobbyMode(to: .createRoom)
        case .joinRoom:
            guard isHostModeSelected || p2p.phase == .idle else { return }
            ArcadeFeedback.shared.playButtonTap()
            if shouldConfirmHostDisconnect {
                pendingHostConfirmAction = .switchToJoin
                showCloseRoomConfirm = true
                return
            }
            appState.switchLobbyMode(to: .joinRoom)
        }
    }

    // MARK: - Host / Join Mode Switcher

    private var lobbyModeSwitcher: some View {
        HStack(spacing: 6) {
            Button {
                requestSwitchLobbyMode(to: .createRoom)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 13, weight: .bold))
                    Text("Host lobby")
                        .font(.system(size: 14, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                }
                .foregroundStyle(isHostModeSelected ? ArcadeTheme.stageInk : ArcadeTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .background(
                    isHostModeSelected ? ArcadeTheme.stageWhite : Color.clear,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isHostModeSelected ? [.isSelected] : [])
            .accessibilityIdentifier("lobby.modeHostButton")

            Button {
                requestSwitchLobbyMode(to: .joinRoom)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "person.badge.plus")
                        .font(.system(size: 13, weight: .bold))
                    Text("Join lobby")
                        .font(.system(size: 14, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                }
                .foregroundStyle(!isHostModeSelected ? ArcadeTheme.stageInk : ArcadeTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .background(
                    !isHostModeSelected ? ArcadeTheme.sky : Color.clear,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(!isHostModeSelected ? [.isSelected] : [])
            .accessibilityIdentifier("lobby.modeJoinButton")
        }
        .padding(4)
        .consolePanel(cornerRadius: 16, fill: ArcadeTheme.surfaceRaised, borderColor: ArcadeTheme.cardBorder)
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

    private func copyRoomCode() {
        guard !p2p.roomCode.isEmpty else { return }
        UIPasteboard.general.string = p2p.roomCode
        didCopyRoomCode = true
        copyFeedbackCount &+= 1
        if !ArcadeTheme.isUITestQuiesce {
            AccessibilityNotification.Announcement("Copied room code \(p2p.roomCode.map(String.init).joined(separator: " "))").post()
        }
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            didCopyRoomCode = false
        }
    }

    private func games(in category: MinigameCategory) -> [MinigameDefinition] {
        switch category {
        case .arcade: return MinigameCatalog.arcadeGames
        case .lumosity: return MinigameCatalog.lumosityGames
        case .brainAge: return MinigameCatalog.brainAgeGames
        }
    }

    private func filterLabel(for category: MinigameCategory) -> String {
        switch category {
        case .arcade: return "Arcade"
        case .lumosity: return "Brain gym"
        case .brainAge: return "Brain Age"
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
                    .font(.system(size: 16, weight: .bold))
                Text("Start hosting room")
                    .font(.system(size: 16, weight: .bold))
            }
            .foregroundStyle(ArcadeTheme.stageInk)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
        }
        .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 13))
        .accessibilityIdentifier("lobby.hostRoomButton")
    }

    // MARK: - Join a Room

    private var joinNearbyCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                if ArcadeTheme.isUITestQuiesce {
                    Image(systemName: "wifi")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ArcadeTheme.sky)
                } else {
                    ProgressView()
                        .tint(ArcadeTheme.sky)
                        .scaleEffect(0.9)
                }
                Text(p2p.statusBanner ?? "Looking for nearby rooms…")
                    .font(.system(size: min(sectionHeadingSize, 17), weight: .semibold))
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
                        if p2p.phase == .connecting && !ArcadeTheme.isUITestQuiesce {
                            ProgressView()
                                .controlSize(.small)
                                .tint(ArcadeTheme.stageInk)
                        } else {
                            Text("Join")
                                .font(.system(size: 15, weight: .bold))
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
                    .font(.system(size: max(11, min(captionSize, 14)), weight: .medium))
                    .foregroundStyle(ArcadeTheme.textTertiary)
            } else if p2p.phase == .connecting {
                HStack(spacing: 8) {
                    Text("Connecting to room \(p2p.roomCode)…")
                        .font(.system(size: min(bodyCopySize, 15), weight: .semibold))
                        .foregroundStyle(ArcadeTheme.sky)
                    Spacer()
                    Button("Cancel") {
                        ArcadeFeedback.shared.playButtonTap()
                        p2p.startBrowsing()
                    }
                    .font(.system(size: min(bodyCopySize, 15), weight: .bold))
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
                    .font(.system(size: min(sectionHeadingSize, 17), weight: .bold))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                Spacer()
                if !p2p.nearbyRooms.isEmpty {
                    Text("\(p2p.nearbyRooms.count) found")
                        .font(.system(size: max(11, min(captionSize, 14)), weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.mint)
                }
            }

            if p2p.nearbyRooms.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No rooms on your network yet")
                        .font(.system(size: min(sectionHeadingSize, 17), weight: .semibold))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                    Text("Ask a friend nearby to tap Host lobby on Wi-Fi or Bluetooth, or type their 4-letter code above.")
                        .font(.system(size: min(bodyCopySize, 16), weight: .regular))
                        .foregroundStyle(ArcadeTheme.textSecondary)
                    Button {
                        requestSwitchLobbyMode(to: .createRoom)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 13, weight: .bold))
                            Text("Host your own lobby instead")
                                .font(.system(size: 13.5, weight: .bold))
                        }
                        .foregroundStyle(ArcadeTheme.gold)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, -4)
                    .padding(.bottom, -6)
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
                                    .font(.system(size: min(sectionHeadingSize, 18), weight: .bold))
                                    .foregroundStyle(ArcadeTheme.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Text("\(MinigameCatalog.definition(for: room.gameId).shortTitle), \(room.playerCount) player\(room.playerCount == 1 ? "" : "s")")
                                    .font(.system(size: max(11, min(captionSize, 15)), weight: .regular))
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
        .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised, borderColor: ArcadeTheme.sky.opacity(0.36))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lobby.joinNearbyCard")
    }

    // MARK: - Active Room Code Plaque (Split-Flap Tiles + Exact 4-Char StaticText Label)

    private var activeRoomCodeCard: some View {
        let accent = p2p.role == .host ? ArcadeTheme.gold : ArcadeTheme.mint
        let chars = Array(p2p.roomCode)

        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(p2p.role == .host ? "Share room code" : "Connected to room")
                            .font(.system(size: max(11, min(captionSize, 14.5)), weight: .semibold))
                            .foregroundStyle(accent)

                        Button {
                            ArcadeFeedback.shared.playButtonTap()
                            copyRoomCode()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: didCopyRoomCode ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 10, weight: .bold))
                                Text(didCopyRoomCode ? "Copied" : "Copy")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(didCopyRoomCode ? ArcadeTheme.mint : ArcadeTheme.textSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(ArcadeTheme.surfaceWell, in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(
                                    didCopyRoomCode ? ArcadeTheme.mint.opacity(0.45) : Color.white.opacity(0.12),
                                    lineWidth: 0.9
                                )
                            )
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, -11)
                        .sensoryFeedback(.success, trigger: copyFeedbackCount) { _, _ in
                            !ArcadeTheme.isUITestQuiesce
                        }
                        .accessibilityLabel(didCopyRoomCode ? "Room code copied" : "Copy room code")
                    }

                    // Exact 4-char AXStaticText with speech spell-out overlaid by decorative split-flap tiles
                    Text(spelledRoomCode)
                        .font(.system(size: 26, weight: .black, design: .monospaced))
                        .foregroundStyle(.clear)
                        .frame(width: 158, height: 48)
                        .overlay {
                            HStack(spacing: 6) {
                                ForEach(0..<max(4, chars.count), id: \.self) { index in
                                    let glyph = index < chars.count ? String(chars[index]) : ""
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(ArcadeTheme.surfaceWell)
                                        Rectangle()
                                            .fill(Color.white.opacity(0.06))
                                            .frame(height: 1)
                                        Text(glyph)
                                            .font(.system(size: 25, weight: .black, design: .monospaced))
                                            .foregroundStyle(ArcadeTheme.stageWhite)
                                    }
                                    .frame(width: 35, height: 48)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(accent.opacity(0.42), lineWidth: 1.1)
                                    )
                                }
                            }
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            ArcadeFeedback.shared.playButtonTap()
                            copyRoomCode()
                        }
                        .accessibilityIdentifier("lobby.roomCodeText")
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 8) {
                    if p2p.role == .client {
                        let isLocked = p2p.isClockLocked
                        HStack(spacing: 5) {
                            Circle()
                                .fill(isLocked ? ArcadeTheme.mint : ArcadeTheme.gold)
                                .frame(width: 7, height: 7)
                            Text(isLocked ? "\(p2p.clockSyncState.bestRttMs) ms" : "Syncing…")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(ArcadeTheme.textPrimary)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(ArcadeTheme.surfaceWell, in: Capsule())
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(isLocked ? "Clock synced, \(p2p.clockSyncState.bestRttMs) milliseconds ping" : "Syncing room clock")
                    }

                    Button(role: .destructive) {
                        if shouldConfirmHostDisconnect {
                            pendingHostConfirmAction = .dismissLobby
                            showCloseRoomConfirm = true
                        } else {
                            p2p.disconnect()
                            dismiss()
                        }
                    } label: {
                        Text(p2p.role == .host ? "Close room" : "Leave room")
                            .font(.system(size: 12.5, weight: .semibold))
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

            if p2p.role == .host {
                HStack(spacing: 7) {
                    Circle()
                        .fill(ArcadeTheme.mint)
                        .frame(width: 7, height: 7)
                    Text(
                        p2p.players.count == 1
                            ? "Live on Wi-Fi & Bluetooth — friends tap Join lobby and enter \(p2p.roomCode)"
                            : "\(p2p.players.count) players connected — everyone starts together"
                    )
                    .font(.system(size: max(11, min(captionSize, 14)), weight: .medium))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
        }
        .padding(16)
        .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised, borderColor: accent.opacity(0.42))
    }

    // MARK: - Connected Players Roster

    private var playersRosterCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Players")
                    .font(.system(size: min(sectionHeadingSize, 18), weight: .bold))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                Text("\(p2p.players.count) of \(P2PMultiplayerSession.maxPlayers)")
                    .font(.system(size: max(11, min(captionSize, 14.5)), weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.textTertiary)
                Spacer()
                if p2p.role == .host && p2p.selectedGame == .wanted {
                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        showFaceStudio = true
                    } label: {
                        Label("Faces (\(faceStore.activeLocalDeck.count))", systemImage: "face.smiling")
                            .font(.system(size: 12.5, weight: .semibold))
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
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(shownName)
                                    .font(.system(size: min(sectionHeadingSize, 18), weight: .semibold))
                                    .foregroundStyle(ArcadeTheme.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                if player.isHost {
                                    Text("Host")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(ArcadeTheme.inkOnGold)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(ArcadeTheme.gold, in: Capsule())
                                }
                            }
                            Text(player.character.displayName)
                                .font(.system(size: max(11, min(captionSize, 14)), weight: .semibold))
                                .foregroundStyle(player.character.darkSurfaceLabelColor)
                        }

                        Spacer(minLength: 6)

                        let isSynced = (p2p.selectedGame != .wanted) || p2p.syncedPlayerIds.contains(player.id)
                        HStack(spacing: 4) {
                            Image(systemName: isSynced ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
                                .font(.system(size: 12, weight: .bold))
                            Text(isSynced ? "Ready" : "Syncing")
                                .font(.system(size: 11.5, weight: .semibold))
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
        .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised)
    }

    // MARK: - Game Picker & Settings (Host) or Waiting Plaque (Client)

    @ViewBuilder
    private var hostOrClientMatchSection: some View {
        if p2p.role == .host {
            let def = MinigameCatalog.definition(for: p2p.selectedGame)
            let gameColor = Color(hex: def.primaryHex)
            let readableGameColor = ArcadeTheme.darkReadableAccent(forHex: def.primaryHex)
            let categoryLabel = def.isCooperative
                ? "\(def.category.displayTitle) · Co-op"
                : def.category.displayTitle

            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 8) {
                    Text("Game")
                        .font(.system(size: min(sectionHeadingSize, 18), weight: .bold))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                    Spacer()
                    Text(categoryLabel)
                        .font(.system(size: max(11, min(captionSize, 14)), weight: .semibold))
                        .foregroundStyle(readableGameColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }

                // 3-category inline segmented filter so players choose from 5-7 games instead of an 18-item flat row
                Picker("Category", selection: $selectedCategory) {
                    ForEach(MinigameCategory.allCases, id: \.self) { category in
                        Text(filterLabel(for: category)).tag(category)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("lobby.categoryPicker")

                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(games(in: selectedCategory)) { item in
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
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(isSelected ? selectedFg : ArcadeTheme.darkReadableAccent(forHex: item.primaryHex))
                                        Text(item.shortTitle)
                                            .font(.system(size: 12.5, weight: .bold))
                                            .lineLimit(1)
                                        if item.isCooperative {
                                            Image(systemName: "person.2.fill")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(isSelected ? selectedFg.opacity(0.92) : ArcadeTheme.coralSoft)
                                                .accessibilityHidden(true)
                                        }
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
                                .id(item.id)
                                .buttonStyle(.plain)
                                .accessibilityLabel(item.isCooperative ? "\(item.shortTitle), co-op" : item.shortTitle)
                                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                                .accessibilityIdentifier("lobby.gamePill.\(item.id.rawValue)")
                            }
                        }
                    }
                    .onAppear {
                        proxy.scrollTo(p2p.selectedGame, anchor: .center)
                    }
                    .onChange(of: p2p.selectedGame) { _, target in
                        if ArcadeTheme.isUITestQuiesce {
                            proxy.scrollTo(target, anchor: .center)
                        } else {
                            withAnimation(.easeOut(duration: 0.22)) {
                                proxy.scrollTo(target, anchor: .center)
                            }
                        }
                    }
                }
                .accessibilityIdentifier("lobby.gamePicker")

                matchSettingsRows(for: def)

                Text(def.summary)
                    .font(.system(size: min(bodyCopySize, 16), weight: .regular))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .padding(15)
            .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised, borderColor: gameColor.opacity(0.32))

            VStack(spacing: 7) {
                Button {
                    guard !appState.isTransitioningToMatch else { return }
                    focusedField = nil
                    ArcadeFeedback.shared.playButtonTap()
                    appState.launchHostMultiplayerGame()
                } label: {
                    let countSuffix = p2p.players.count > 1 ? " (\(p2p.players.count) players)" : ""
                    HStack(spacing: 9) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .bold))
                        Text("Start \(def.shortTitle)\(countSuffix)")
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(ArcadeTheme.stageInk)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 54)
                }
                .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 13))
                .disabled(appState.isTransitioningToMatch)
                .opacity(appState.isTransitioningToMatch ? 0.65 : 1.0)
                .accessibilityIdentifier("lobby.startMatchButton")

                if p2p.players.count == 1 {
                    Text("Waiting for friends? Share code \(p2p.roomCode), or start now to play solo in this lobby.")
                        .font(.system(size: max(11, min(captionSize, 14)), weight: .medium))
                        .foregroundStyle(ArcadeTheme.textTertiary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            let def = MinigameCatalog.definition(for: p2p.selectedGame)
            VStack(spacing: 8) {
                if ArcadeTheme.isUITestQuiesce {
                    Image(systemName: "clock")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(ArcadeTheme.gold)
                } else {
                    ProgressView().tint(ArcadeTheme.gold)
                }
                HStack(spacing: 6) {
                    if def.isCooperative {
                        Image(systemName: "person.2.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(ArcadeTheme.coralSoft)
                    }
                    Text("Waiting for host to start \(def.shortTitle)")
                        .font(.system(size: min(sectionHeadingSize, 18), weight: .bold))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                }
                .multilineTextAlignment(.center)
                Text(clientGameSummary(for: p2p.selectedGame))
                    .font(.system(size: min(bodyCopySize, 16), weight: .regular))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(20)
            .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised)
        }
    }

    @ViewBuilder
    private func matchSettingsRows(for def: MinigameDefinition) -> some View {
        let pickerMaxWidth: CGFloat = dynamicTypeSize.isAccessibilitySize ? .infinity : 178

        switch p2p.selectedGame {
        case .wanted:
            settingRow("Rounds") {
                Picker("Rounds", selection: $p2p.matchConfig.totalRounds) {
                    Text("5").tag(5)
                    Text("10").tag(10)
                    Text("15").tag(15)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 156, maxWidth: pickerMaxWidth)
            }
            settingRow("Starting level") {
                Picker("Starting level", selection: $p2p.matchConfig.startingLevel) {
                    Text("Lv.1").tag(1)
                    Text("Lv.3").tag(3)
                    Text("Lv.6").tag(6)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 156, maxWidth: pickerMaxWidth)
            }

        case .timber:
            settingRow("Difficulty") {
                Picker("Difficulty", selection: $p2p.timberConfig.difficulty) {
                    Text("Normal").tag(1)
                    Text("Hard").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 156, maxWidth: pickerMaxWidth)
            }
            settingRow("Target chops") {
                Picker("Target chops", selection: $p2p.timberConfig.targetChops) {
                    Text("40").tag(40)
                    Text("60").tag(60)
                    Text("100").tag(100)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 156, maxWidth: pickerMaxWidth)
            }
            settingRow("Time limit") {
                Picker("Time limit", selection: $p2p.timberConfig.durationSeconds) {
                    Text("30s").tag(30.0)
                    Text("45s").tag(45.0)
                    Text("60s").tag(60.0)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 156, maxWidth: pickerMaxWidth)
            }

        case .colorDrop:
            settingRow("Difficulty") {
                Picker("Difficulty", selection: $p2p.colorDropConfig.difficulty) {
                    Text("Normal").tag(1)
                    Text("Hard").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 156, maxWidth: pickerMaxWidth)
            }
            settingRow("Win rule") {
                Picker("Win rule", selection: $p2p.colorDropConfig.targetClears) {
                    Text("Survival").tag(0)
                    Text("50 balls").tag(50)
                    Text("80 balls").tag(80)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 168, maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : 204)
            }

        case .mathletics:
            settingRow("Difficulty") {
                Picker("Math level", selection: $p2p.mathleticsConfig.level) {
                    Text("Lv.1").tag(1)
                    Text("Lv.2").tag(2)
                    Text("Lv.3").tag(3)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 156, maxWidth: pickerMaxWidth)
            }
            settingRow("Time limit") {
                Picker("Time limit", selection: $p2p.mathleticsConfig.durationSeconds) {
                    Text("30s").tag(30.0)
                    Text("60s").tag(60.0)
                    Text("90s").tag(90.0)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 156, maxWidth: pickerMaxWidth)
            }

        case .overload:
            settingRow("Difficulty") {
                Picker("Difficulty", selection: $p2p.overloadConfig.difficulty) {
                    Text("Normal").tag(1)
                    Text("Hard").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 156, maxWidth: pickerMaxWidth)
            }
            settingRow("Shift") {
                Picker("Shift", selection: $p2p.overloadConfig.targetSectors) {
                    Text("5 sectors").tag(5)
                    Text("Endless").tag(0)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 168, maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : 194)
            }
            settingRow("Shared shields") {
                Picker("Shared shields", selection: $p2p.overloadConfig.maxShields) {
                    Text("1").tag(1)
                    Text("3").tag(3)
                    Text("5").tag(5)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 156, maxWidth: pickerMaxWidth)
            }
            settingRow("Timer") {
                Picker("Timer", selection: Binding(
                    get: { p2p.overloadConfig.durationSeconds ?? 0.0 },
                    set: { p2p.overloadConfig.durationSeconds = ($0 <= 0.0) ? nil : $0 }
                )) {
                    Text("Off").tag(0.0)
                    Text("90s").tag(90.0)
                    Text("120s").tag(120.0)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 156, maxWidth: pickerMaxWidth)
            }

        case .starSnatch:
            settingRow("Difficulty") {
                Picker("Difficulty", selection: $p2p.starSnatchConfig.difficulty) {
                    Text("Normal").tag(1)
                    Text("Hard").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 156, maxWidth: pickerMaxWidth)
            }
            settingRow("Rounds") {
                Picker("Rounds", selection: $p2p.starSnatchConfig.totalRounds) {
                    Text("5").tag(5)
                    Text("7").tag(7)
                    Text("10").tag(10)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 156, maxWidth: pickerMaxWidth)
            }

        case .speedMatch, .memoryMatrix, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow, .echoPulse,
             .lowToHigh, .headCount, .triangleMath, .connectMaze, .numberCruncher, .timeLapse:
            let usesLives = p2p.brainConfig.resolvedUsesLives(for: p2p.selectedGame)
            settingRow("Difficulty") {
                Picker("Difficulty", selection: $p2p.brainConfig.difficulty) {
                    Text("Normal").tag(1)
                    Text("Hard").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 156, maxWidth: pickerMaxWidth)
            }

            settingRow("Mode") {
                Picker("Mode", selection: Binding(
                    get: { p2p.brainConfig.resolvedUsesLives(for: p2p.selectedGame) },
                    set: { p2p.brainConfig.useLivesMode = $0 }
                )) {
                    Text("Timed").tag(false)
                    Text("Lives").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 156, maxWidth: pickerMaxWidth)
            }

            if usesLives {
                settingRow("Lives") {
                    Picker("Lives", selection: Binding(
                        get: { p2p.brainConfig.livesCount ?? 3 },
                        set: { p2p.brainConfig.livesCount = $0 }
                    )) {
                        Text("1").tag(1)
                        Text("3").tag(3)
                        Text("5").tag(5)
                    }
                    .pickerStyle(.segmented)
                    .frame(minWidth: 156, maxWidth: pickerMaxWidth)
                }
            } else {
                settingRow("Time limit") {
                    Picker("Time limit", selection: $p2p.brainConfig.durationSeconds) {
                        Text("30s").tag(30.0)
                        Text("45s").tag(45.0)
                        Text("60s").tag(60.0)
                        Text("90s").tag(90.0)
                    }
                    .pickerStyle(.segmented)
                    .frame(minWidth: 168, maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : 204)
                }
            }
        }
    }

    @ViewBuilder
    private func settingRow<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: min(sectionHeadingSize, 18), weight: .semibold))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                control()
            }
        } else {
            HStack {
                Text(title)
                    .font(.system(size: min(sectionHeadingSize, 17), weight: .semibold))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
                Spacer(minLength: 8)
                control()
            }
        }
    }

    // MARK: - Player Identity Card

    private var playerIdentityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your profile")
                .font(.system(size: min(sectionHeadingSize, 18), weight: .bold))
                .foregroundStyle(ArcadeTheme.textPrimary)

            HStack(spacing: 10) {
                Image(uiImage: CharacterPortraitCache.portrait(for: p2p.localCharacter))
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 34, height: 34)
                    .frame(width: 46, height: 46)
                    .background(p2p.localCharacter.primaryColor.opacity(0.22), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(p2p.localCharacter.primaryColor.opacity(0.60), lineWidth: 1.2)
                    )
                    .accessibilityHidden(true)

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
                    .font(.system(size: 15.5, weight: .semibold))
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
        .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised)
    }

    private func clientGameSummary(for game: MinigameID) -> String {
        switch game {
        case .wanted:
            return "\(p2p.matchConfig.totalRounds) escalating rounds starting at level \(p2p.matchConfig.startingLevel)."
        case .timber:
            let diff = p2p.timberConfig.difficulty >= 2 ? "hard" : "normal"
            return "First to \(p2p.timberConfig.targetChops) chops within \(Int(p2p.timberConfig.durationSeconds))s (\(diff) difficulty)."
        case .colorDrop:
            let diff = p2p.colorDropConfig.difficulty >= 2 ? "hard" : "normal"
            if p2p.colorDropConfig.targetClears > 0 {
                return "First to clear \(p2p.colorDropConfig.targetClears) balls or last survivor wins (\(diff) difficulty)."
            }
            return "Last player standing wins (\(diff) difficulty). Wrong taps push the chain closer to the laser."
        case .mathletics:
            return "\(Int(p2p.mathleticsConfig.durationSeconds))-second mental math race at level \(p2p.mathleticsConfig.level)."
        case .overload:
            let diff = p2p.overloadConfig.difficulty >= 2 ? "hard" : "normal"
            let shift = p2p.overloadConfig.targetSectors == 0
                ? "Endless shift"
                : "\(p2p.overloadConfig.targetSectors)-sector shift"
            let shields = p2p.overloadConfig.maxShields
            let shieldLabel = shields == 1 ? "1 shield" : "\(shields) shields"
            let timerNote = p2p.overloadConfig.durationSeconds.map { ", \(Int($0.rounded()))s timer" } ?? ""
            return "Co-op · \(shift), \(diff) difficulty, shared \(shieldLabel)\(timerNote). Shout directives to teammates."
        case .starSnatch:
            let diff = p2p.starSnatchConfig.difficulty >= 2 ? "hard" : "normal"
            return "\(p2p.starSnatchConfig.totalRounds) quick-draw duel rounds, \(diff) difficulty. Watch for feints."
        case .speedMatch, .memoryMatrix, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow, .echoPulse,
             .lowToHigh, .headCount, .triangleMath, .connectMaze, .numberCruncher, .timeLapse:
            let diff = p2p.brainConfig.difficulty >= 2 ? "Hard" : "Normal"
            if p2p.brainConfig.resolvedUsesLives(for: game) {
                return "\(p2p.brainConfig.resolvedMaxLives(for: game)) lives, no timer, \(diff.lowercased()) difficulty. Everyone plays the same board."
            }
            return "\(Int(p2p.brainConfig.durationSeconds)) seconds, \(diff.lowercased()) difficulty. Everyone plays the same board."
        }
    }
}

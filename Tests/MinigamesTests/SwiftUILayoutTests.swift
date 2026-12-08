import SwiftUI
import UIKit
import XCTest
@testable import Minigames

/// Mounts every app screen into real UIHostingControllers at both iPhone SE (375x667)
/// and iPhone 16 Pro (393x852) viewports and verifies clean layout & non-empty rendering.
@MainActor
final class SwiftUILayoutTests: XCTestCase {
    private let viewports: [(String, CGSize)] = [
        ("iPhoneSE", CGSize(width: 375, height: 667)),
        ("iPhone16Pro", CGSize(width: 393, height: 852))
    ]

    func testAllViewsLayoutAndRenderCleanlyAcrossPhoneSizes() {
        let appState = AppState()

        for (deviceName, size) in viewports {
            // 1. HomeView (Create a Room, Join a Room, Play Solo)
            assertRendersCleanly(
                HomeView(
                    appState: appState,
                    faceStore: appState.faceStore,
                    updater: appState.updater,
                    p2p: appState.p2pSession
                ),
                size: size,
                label: "HomeView-\(deviceName)"
            )

            // 2. FaceStudioView
            assertRendersCleanly(
                FaceStudioView(faceStore: appState.faceStore),
                size: size,
                label: "FaceStudioView-\(deviceName)"
            )

            // 3a. LobbyView — Create a Room (Host)
            appState.lobbyEntryMode = .createRoom
            appState.p2pSession.configureForLoopbackHost(
                roomCode: "ABCD",
                players: [
                    PlayerProfile(id: appState.p2pSession.localPlayerId, displayName: "MarioHost", character: .mario, isHost: true),
                    PlayerProfile(id: "guest-1", displayName: "LuigiGuest", character: .luigi, isHost: false)
                ]
            )
            assertRendersCleanly(
                LobbyView(appState: appState, p2p: appState.p2pSession, faceStore: appState.faceStore),
                size: size,
                label: "LobbyCreateRoom-\(deviceName)"
            )
            appState.p2pSession.disconnect()

            // 3b. LobbyView — Join a Room (Client browsing)
            appState.lobbyEntryMode = .joinRoom
            assertRendersCleanly(
                LobbyView(appState: appState, p2p: appState.p2pSession, faceStore: appState.faceStore),
                size: size,
                label: "LobbyJoinRoom-\(deviceName)"
            )
            appState.p2pSession.disconnect()

            // 4. UpdateSheetView
            assertRendersCleanly(
                UpdateSheetView(updater: appState.updater),
                size: size,
                label: "UpdateSheetView-\(deviceName)"
            )

            // 5. WantedGameView (active game board)
            appState.wantedViewModel.startSoloArcade()
            assertRendersCleanly(
                WantedGameView(viewModel: appState.wantedViewModel, onExit: {}),
                size: size,
                label: "WantedGameView-\(deviceName)"
            )

            // 6. WantedResultsView
            assertRendersCleanly(
                WantedResultsView(viewModel: appState.wantedViewModel, onPlayAgain: {}, onExit: {}),
                size: size,
                label: "WantedResultsView-\(deviceName)"
            )
            appState.wantedViewModel.leaveMatch()

            // 7. TimberGameView (endless tree chop)
            appState.timberViewModel.startSoloSprint()
            assertRendersCleanly(
                TimberGameView(viewModel: appState.timberViewModel, onExit: {}),
                size: size,
                label: "TimberGameView-\(deviceName)"
            )

            // 8. TimberResultsView
            assertRendersCleanly(
                TimberResultsView(viewModel: appState.timberViewModel, onPlayAgain: {}, onExit: {}),
                size: size,
                label: "TimberResultsView-\(deviceName)"
            )
            appState.timberViewModel.leaveMatch()

            // 9. MathleticsGameView & MathleticsResultsView (60s Live Mental Math Race)
            appState.mathleticsViewModel.startSolo()
            assertRendersCleanly(
                MathleticsGameView(viewModel: appState.mathleticsViewModel, onExit: {}),
                size: size,
                label: "MathleticsGameView-\(deviceName)"
            )
            assertRendersCleanly(
                MathleticsResultsView(viewModel: appState.mathleticsViewModel, onPlayAgain: {}, onExit: {}),
                size: size,
                label: "MathleticsResultsView-\(deviceName)"
            )
            appState.mathleticsViewModel.leaveMatch()

            // 10. All 12 Lumosity & DS Brain Age minigames render cleanly across phone sizes
            for id in MinigameID.allCases where id.isBrainTraining {
                appState.brainSession.startSolo(gameId: id, seed: 4242)
                assertRendersCleanly(
                    BrainGameHostView(session: appState.brainSession, onExit: {}),
                    size: size,
                    label: "BrainGame-\(id.rawValue)-\(deviceName)"
                )
                appState.brainSession.leaveMatch()
            }

            // 11. BrainResultsView (classic DS Brain Age red ink stamp + podium)
            appState.brainSession.startSolo(gameId: .timeLapse, leadInMs: 0, seed: 4242)
            assertRendersCleanly(
                BrainResultsView(
                    session: appState.brainSession,
                    isLightTheme: true,
                    accentColor: Color(hex: MinigameCatalog.timeLapse.primaryHex),
                    onPlayAgain: { _ in },
                    onExit: {}
                ),
                size: size,
                label: "BrainResultsView-\(deviceName)"
            )
            appState.brainSession.leaveMatch()
        }
    }

    private func assertRendersCleanly<V: View>(_ view: V, size: CGSize, label: String) {
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        XCTAssertEqual(host.view.bounds.size.width, size.width, accuracy: 0.5, "\(label) width mismatch")
        XCTAssertEqual(host.view.bounds.size.height, size.height, accuracy: 0.5, "\(label) height mismatch")

        let renderer = UIGraphicsImageRenderer(size: size)
        let snapshot = renderer.image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        XCTAssertGreaterThan(snapshot.size.width, 0, "\(label) rendered empty width")
        XCTAssertGreaterThan(snapshot.size.height, 0, "\(label) rendered empty height")
    }
}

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

            // 9. HotRopeJumpView (Mario Party fiery rope jump)
            appState.hotRopeJumpViewModel.startSolo()
            assertRendersCleanly(
                HotRopeJumpView(viewModel: appState.hotRopeJumpViewModel, onExit: {}),
                size: size,
                label: "HotRopeJumpView-\(deviceName)"
            )
            appState.hotRopeJumpViewModel.leaveMatch()

            // 10. SnowballSummitView (Mario Party snowy peak brawl)
            appState.snowballSummitViewModel.startSolo()
            assertRendersCleanly(
                SnowballSummitView(viewModel: appState.snowballSummitViewModel, onExit: {}),
                size: size,
                label: "SnowballSummitView-\(deviceName)"
            )
            appState.snowballSummitViewModel.leaveMatch()

            // 11. BooksquirmView (Mario Party storybook dodge)
            appState.booksquirmViewModel.startSolo()
            assertRendersCleanly(
                BooksquirmView(viewModel: appState.booksquirmViewModel, onExit: {}),
                size: size,
                label: "BooksquirmView-\(deviceName)"
            )
            appState.booksquirmViewModel.leaveMatch()

            // 12. MathleticsGameView & MathleticsResultsView (60s Live Mental Math Race)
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

            // 13. PartyResultsView (shared Mario Party podium)
            assertRendersCleanly(
                PartyResultsView(
                    gameTitle: "Booksquirm",
                    metricLabel: "PAGES",
                    accentColor: ArcadeTheme.gold,
                    standings: PlayableCharacter.allCases.enumerated().map { idx, ch in
                        PartyPlayerStanding(
                            playerId: "p-\(idx)",
                            displayName: ch.displayName,
                            character: ch,
                            isBot: idx > 0,
                            isAlive: idx == 0,
                            score: 10 - idx * 2,
                            survivedMs: 25_000 - idx * 4_000
                        )
                    },
                    localPlayerId: "p-0",
                    canRestart: true,
                    bestRecordText: "BEST RECORD: 10 PAGES",
                    onPlayAgain: {},
                    onExit: {}
                ),
                size: size,
                label: "PartyResultsView-\(deviceName)"
            )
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

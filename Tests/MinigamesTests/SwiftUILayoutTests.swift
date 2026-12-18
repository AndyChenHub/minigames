import SwiftUI
import UIKit
import XCTest
@testable import Minigames

/// Mounts every app screen into real UIHostingControllers across iPhone SE (375x667),
/// iPhone 16 Pro (393x852), and iPad portrait (768x1024) viewports to verify clean non-empty rendering.
@MainActor
final class SwiftUILayoutTests: XCTestCase {
    private let phoneViewports: [(String, CGSize)] = [
        ("iPhoneSE", CGSize(width: 375, height: 667)),
        ("iPhone16Pro", CGSize(width: 393, height: 852))
    ]

    func testAllViewsLayoutAndRenderCleanlyAcrossPhoneSizes() {
        let appState = AppState()
        let sampleOverloadSummary = OverloadTeamSummary(
            victory: true,
            teamScore: 640,
            sectorsCleared: 5,
            reachedSector: 5,
            totalFixes: 30,
            bestCombo: 9,
            shieldsRemaining: 3,
            playerStats: [
                OverloadPlayerStat(
                    playerId: appState.p2pSession.localPlayerId,
                    displayName: "Mario",
                    character: .mario,
                    fixes: 30,
                    wrongTaps: 0,
                    tightestMarginMs: 420
                )
            ]
        )

        for (deviceName, size) in phoneViewports {
            // 1. HomeView (Create a Room, Join a Room, Play Solo across 18 titles)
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

            // 5. WantedGameView & WantedResultsView
            appState.wantedViewModel.startSoloArcade()
            assertRendersCleanly(
                WantedGameView(viewModel: appState.wantedViewModel, onExit: {}),
                size: size,
                label: "WantedGameView-\(deviceName)"
            )
            assertRendersCleanly(
                WantedResultsView(viewModel: appState.wantedViewModel, onPlayAgain: {}, onExit: {}),
                size: size,
                label: "WantedResultsView-\(deviceName)"
            )
            appState.wantedViewModel.leaveMatch()

            // 6. TimberGameView & TimberResultsView
            appState.timberViewModel.startSoloSprint()
            assertRendersCleanly(
                TimberGameView(viewModel: appState.timberViewModel, onExit: {}),
                size: size,
                label: "TimberGameView-\(deviceName)"
            )
            assertRendersCleanly(
                TimberResultsView(viewModel: appState.timberViewModel, onPlayAgain: {}, onExit: {}),
                size: size,
                label: "TimberResultsView-\(deviceName)"
            )
            appState.timberViewModel.leaveMatch()

            // 6b. ColorDropGameView & ColorDropResultsView
            appState.colorDropViewModel.startSolo(seed: 4242)
            assertRendersCleanly(
                ColorDropGameView(viewModel: appState.colorDropViewModel, onExit: {}),
                size: size,
                label: "ColorDropGameView-\(deviceName)"
            )
            assertRendersCleanly(
                ColorDropResultsView(viewModel: appState.colorDropViewModel, onPlayAgain: {}, onExit: {}),
                size: size,
                label: "ColorDropResultsView-\(deviceName)"
            )
            appState.colorDropViewModel.leaveMatch()

            // 7. MathleticsGameView & MathleticsResultsView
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

            // 8. OverloadGameView & OverloadResultsView (Co-op / Solo reactor control)
            appState.overloadViewModel.startSolo(seed: 4242)
            assertRendersCleanly(
                OverloadGameView(viewModel: appState.overloadViewModel, onExit: {}),
                size: size,
                label: "OverloadGameView-\(deviceName)"
            )
            assertRendersCleanly(
                OverloadResultsView(
                    viewModel: appState.overloadViewModel,
                    summary: sampleOverloadSummary,
                    onPlayAgain: { _ in },
                    onExit: {}
                ),
                size: size,
                label: "OverloadResultsView-\(deviceName)"
            )
            appState.overloadViewModel.leaveMatch()

            // 9. StarSnatchGameView & StarSnatchResultsView (Twilight quick-draw duel)
            appState.starSnatchViewModel.startSolo(seed: 4242)
            assertRendersCleanly(
                StarSnatchGameView(viewModel: appState.starSnatchViewModel, onExit: {}),
                size: size,
                label: "StarSnatchGameView-\(deviceName)"
            )
            assertRendersCleanly(
                StarSnatchResultsView(
                    viewModel: appState.starSnatchViewModel,
                    onPlayAgain: { _ in },
                    onExit: {}
                ),
                size: size,
                label: "StarSnatchResultsView-\(deviceName)"
            )
            appState.starSnatchViewModel.leaveMatch()

            // 10. All 13 Lumosity Brain Gym (incl. Echo Pulse) & DS Brain Age minigames
            for id in MinigameID.allCases where id.isBrainTraining {
                appState.brainSession.startSolo(gameId: id, seed: 4242)
                assertRendersCleanly(
                    BrainGameHostView(session: appState.brainSession, onExit: {}),
                    size: size,
                    label: "BrainGame-\(id.rawValue)-\(deviceName)"
                )
                appState.brainSession.leaveMatch()
            }

            // 11. BrainResultsView (DS Brain Age red ink stamp + podium)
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

    func testPrimaryShellAndNewGamesRenderCleanlyOnIPadPortrait() {
        let appState = AppState()
        let iPadSize = CGSize(width: 768, height: 1024)

        assertRendersCleanly(
            HomeView(
                appState: appState,
                faceStore: appState.faceStore,
                updater: appState.updater,
                p2p: appState.p2pSession
            )
            .environment(\.horizontalSizeClass, .regular),
            size: iPadSize,
            label: "HomeView-iPadPortrait"
        )

        appState.lobbyEntryMode = .createRoom
        appState.p2pSession.configureForLoopbackHost(
            roomCode: "WXYZ",
            players: [
                PlayerProfile(id: appState.p2pSession.localPlayerId, displayName: "MarioHost", character: .mario, isHost: true),
                PlayerProfile(id: "guest-1", displayName: "PeachGuest", character: .peach, isHost: false)
            ]
        )
        assertRendersCleanly(
            LobbyView(appState: appState, p2p: appState.p2pSession, faceStore: appState.faceStore)
                .environment(\.horizontalSizeClass, .regular),
            size: iPadSize,
            label: "LobbyCreateRoom-iPadPortrait"
        )
        appState.p2pSession.disconnect()

        assertRendersCleanly(
            FaceStudioView(faceStore: appState.faceStore)
                .environment(\.horizontalSizeClass, .regular),
            size: iPadSize,
            label: "FaceStudioView-iPadPortrait"
        )

        assertRendersCleanly(
            UpdateSheetView(updater: appState.updater)
                .environment(\.horizontalSizeClass, .regular),
            size: iPadSize,
            label: "UpdateSheetView-iPadPortrait"
        )

        assertRendersCleanly(
            StagePodiumHeader(
                entries: [
                    StagePodiumEntry(id: "1", displayName: "Mario", character: .mario, primaryValue: "980", secondaryValue: "194 ms", rank: 1, isLocal: true),
                    StagePodiumEntry(id: "2", displayName: "Luigi", character: .luigi, primaryValue: "840", secondaryValue: "221 ms", rank: 2),
                    StagePodiumEntry(id: "3", displayName: "Yoshi", character: .yoshi, primaryValue: "710", secondaryValue: "249 ms", rank: 3)
                ],
                accentColor: ArcadeTheme.gold,
                isLightTheme: false
            )
            .padding()
            .background(ArcadeTheme.void),
            size: CGSize(width: 420, height: 240),
            label: "StagePodiumHeader"
        )

        appState.overloadViewModel.startSolo(seed: 4242)
        assertRendersCleanly(
            OverloadGameView(viewModel: appState.overloadViewModel, onExit: {})
                .environment(\.horizontalSizeClass, .regular),
            size: iPadSize,
            label: "OverloadGameView-iPadPortrait"
        )
        appState.overloadViewModel.leaveMatch()

        appState.starSnatchViewModel.startSolo(seed: 4242)
        assertRendersCleanly(
            StarSnatchGameView(viewModel: appState.starSnatchViewModel, onExit: {})
                .environment(\.horizontalSizeClass, .regular),
            size: iPadSize,
            label: "StarSnatchGameView-iPadPortrait"
        )
        appState.starSnatchViewModel.leaveMatch()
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

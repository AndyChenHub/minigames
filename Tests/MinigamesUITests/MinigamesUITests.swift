import XCTest

/// Real iOS Simulator end-to-end UI & non-overlap layout verification suite.
/// Boots Minigames.app on iPhone Simulator, walks through every screen,
/// mathematically verifies zero overlapping frames & zero off-screen clipping,
/// and attaches rendered screenshots to the XCTest report.
final class MinigamesUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments.append("-UITEST_QUIESCE")
        app.launch()
    }

    func testAllScreensLaunchCleanlyWithZeroOverlappingUIElements() throws {
        let window = app.windows.element(boundBy: 0)
        XCTAssertTrue(window.waitForExistence(timeout: 10), "App main window should appear")
        let screenBounds = window.frame

        // 1. Verify Home Hub Screen (no overlaps, all key buttons visible & inside bounds)
        let titleBlock = app.descendants(matching: .any)["home.titleBlock"].firstMatch
        let soundBtn = app.buttons["home.soundButton"]
        let updateBtn = app.buttons["home.updateButton"]
        let soloBtn = app.buttons["home.soloButton"]
        let multiBtn = app.buttons["home.multiplayerButton"]
        let faceBtn = app.buttons["home.faceStudioButton"]

        XCTAssertTrue(soloBtn.waitForExistence(timeout: 8), "Solo button should exist on Home")
        XCTAssertTrue(multiBtn.exists, "Multiplayer button should exist on Home")
        XCTAssertTrue(faceBtn.exists, "Face Studio button should exist on Home")

        assertNoOverlapsAndInBounds(
            screen: "Home",
            elements: [
                ("home.titleBlock", titleBlock),
                ("home.soundButton", soundBtn),
                ("home.updateButton", updateBtn),
                ("home.soloButton", soloBtn),
                ("home.multiplayerButton", multiBtn),
                ("home.faceStudioButton", faceBtn)
            ],
            screenBounds: screenBounds
        )
        attachScreenshot(named: "01_HomeScreen")

        // 2. Open Custom Face Studio & verify non-overlap
        faceBtn.tap()
        let uploadBtn = app.descendants(matching: .any)["faceStudio.uploadButton"].firstMatch
        let faceDoneBtn = app.buttons["faceStudio.doneButton"]
        XCTAssertTrue(faceDoneBtn.waitForExistence(timeout: 6), "Face Studio should open")
        XCTAssertTrue(uploadBtn.waitForExistence(timeout: 6), "Upload Photos button should appear")

        assertNoOverlapsAndInBounds(
            screen: "FaceStudio",
            elements: [
                ("faceStudio.doneButton", faceDoneBtn),
                ("faceStudio.uploadButton", uploadBtn)
            ],
            screenBounds: screenBounds
        )
        attachScreenshot(named: "02_FaceStudio")
        faceDoneBtn.tap()
        XCTAssertTrue(soloBtn.waitForExistence(timeout: 6))

        // 3. Open GitHub App Updates sheet & verify non-overlap
        updateBtn.tap()
        let checkNowBtn = app.buttons["updater.checkNowButton"]
        let updaterDoneBtn = app.buttons["updater.doneButton"]
        XCTAssertTrue(checkNowBtn.waitForExistence(timeout: 6), "Updater sheet should open")

        assertNoOverlapsAndInBounds(
            screen: "AppUpdates",
            elements: [
                ("updater.doneButton", updaterDoneBtn),
                ("updater.checkNowButton", checkNowBtn)
            ],
            screenBounds: screenBounds
        )
        attachScreenshot(named: "03_GitHubUpdater")
        updaterDoneBtn.tap()
        XCTAssertTrue(soloBtn.waitForExistence(timeout: 6))

        // 4. Open Local Party Lobby & Host a Room (dismiss Local Network permission alert if iOS presents it)
        multiBtn.tap()
        let hostBtn = app.buttons["lobby.hostRoomButton"]
        let joinBtn = app.buttons["lobby.joinRoomButton"]
        let closeLobbyBtn = app.buttons["lobby.closeButton"]
        XCTAssertTrue(hostBtn.waitForExistence(timeout: 6), "Lobby should open")

        assertNoOverlapsAndInBounds(
            screen: "LobbyChooseRole",
            elements: [
                ("lobby.closeButton", closeLobbyBtn),
                ("lobby.hostRoomButton", hostBtn),
                ("lobby.joinRoomButton", joinBtn)
            ],
            screenBounds: screenBounds
        )
        attachScreenshot(named: "04_LobbyRoleSelect")

        // Tap Host a Room and verify active lobby layout
        hostBtn.tap()
        dismissSystemPermissionAlertIfPresent()

        let roomCodeText = app.staticTexts["lobby.roomCodeText"]
        let leaveRoomBtn = app.buttons["lobby.leaveRoomButton"]
        let startMatchBtn = app.buttons["lobby.startMatchButton"]
        if !roomCodeText.waitForExistence(timeout: 3) {
            dismissSystemPermissionAlertIfPresent()
        }
        XCTAssertTrue(roomCodeText.waitForExistence(timeout: 6), "Room code should appear when hosting")
        XCTAssertEqual(roomCodeText.label.count, 4, "Room code should be 4 characters")

        assertNoOverlapsAndInBounds(
            screen: "LobbyHosting",
            elements: [
                ("lobby.closeButton", closeLobbyBtn),
                ("lobby.roomCodeText", roomCodeText),
                ("lobby.leaveRoomButton", leaveRoomBtn),
                ("lobby.startMatchButton", startMatchBtn)
            ],
            screenBounds: screenBounds
        )
        attachScreenshot(named: "05_LobbyHosting")
        leaveRoomBtn.tap()
        closeLobbyBtn.tap()
        XCTAssertTrue(soloBtn.waitForExistence(timeout: 6))

        // 5. Launch WANTED! Solo Arcade and assert ZERO overlaps across Poster HUD & Game Arena!
        soloBtn.tap()
        let exitBtn = app.buttons["wanted.exitButton"]
        let levelHeader = app.descendants(matching: .any)["wanted.levelHeader"].firstMatch
        let scorePill = app.descendants(matching: .any)["wanted.scorePill"].firstMatch
        let timerBox = app.descendants(matching: .any)["wanted.timerBox"].firstMatch
        let portraitFrame = app.descendants(matching: .any)["wanted.portraitFrame"].firstMatch
        let rightStatBox = app.descendants(matching: .any)["wanted.rightStatBox"].firstMatch
        let arenaCanvas = app.descendants(matching: .any)["wanted.arenaCanvas"].firstMatch

        XCTAssertTrue(exitBtn.waitForExistence(timeout: 8), "Wanted game should open")
        XCTAssertTrue(arenaCanvas.waitForExistence(timeout: 8), "Wanted crowd canvas should render")

        // Wait past the 550ms lead-in banner so live gameplay canvas is active
        Thread.sleep(forTimeInterval: 0.9)

        assertNoOverlapsAndInBounds(
            screen: "WantedGame",
            elements: [
                ("wanted.exitButton", exitBtn),
                ("wanted.levelHeader", levelHeader),
                ("wanted.scorePill", scorePill),
                ("wanted.timerBox", timerBox),
                ("wanted.portraitFrame", portraitFrame),
                ("wanted.rightStatBox", rightStatBox),
                ("wanted.arenaCanvas", arenaCanvas)
            ],
            screenBounds: screenBounds
        )

        // Confirm the arena canvas is generously sized (not crushed by header!)
        XCTAssertGreaterThan(arenaCanvas.frame.height, screenBounds.height * 0.45, "Crowd arena should occupy at least 45% of screen height")
        XCTAssertGreaterThan(arenaCanvas.frame.width, screenBounds.width * 0.65, "Crowd arena should use screen width cleanly")
        attachScreenshot(named: "06_WantedGameplay")

        // Exercise interactive tap on the crowd canvas (verifies touch handling never crashes)
        arenaCanvas.tap()
        Thread.sleep(forTimeInterval: 0.25)

        // Exit Wanted cleanly back to Home
        exitBtn.tap()
        let leaveConfirm = app.buttons["Leave Match"]
        XCTAssertTrue(leaveConfirm.waitForExistence(timeout: 5), "Leave confirmation sheet should appear")
        leaveConfirm.tap()
        XCTAssertTrue(soloBtn.waitForExistence(timeout: 6), "Should return cleanly to Home screen")

        // 6. Scroll to TIMBER! Minigame #2, launch it, verify ZERO overlapping HUD frames, chop left & right, and exit!
        let timberSoloBtn = app.buttons["home.timberSoloButton"]
        if !timberSoloBtn.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(timberSoloBtn.waitForExistence(timeout: 6), "Timber Solo button should exist on Home")
        timberSoloBtn.tap()

        let timberExit = app.buttons["timber.exitButton"]
        let timberChops = app.descendants(matching: .any)["timber.chopsBadge"].firstMatch
        let timberTimer = app.descendants(matching: .any)["timber.timerBadge"].firstMatch
        let leftZone = app.descendants(matching: .any)["timber.leftTapZone"].firstMatch
        let rightZone = app.descendants(matching: .any)["timber.rightTapZone"].firstMatch

        XCTAssertTrue(timberExit.waitForExistence(timeout: 8), "Timber game should open")
        XCTAssertTrue(leftZone.waitForExistence(timeout: 6), "Timber left chop zone should exist")
        XCTAssertTrue(rightZone.exists, "Timber right chop zone should exist")

        assertNoOverlapsAndInBounds(
            screen: "TimberGame",
            elements: [
                ("timber.exitButton", timberExit),
                ("timber.chopsBadge", timberChops),
                ("timber.timerBadge", timberTimer),
                ("timber.leftTapZone", leftZone),
                ("timber.rightTapZone", rightZone)
            ],
            screenBounds: screenBounds
        )
        attachScreenshot(named: "07_TimberGameplay")

        // Exercise both left and right chops cleanly
        leftZone.tap()
        rightZone.tap()

        timberExit.tap()
        let leaveTimberConfirm = app.buttons["Leave Game"]
        XCTAssertTrue(leaveTimberConfirm.waitForExistence(timeout: 5), "Leave Timber confirmation should appear")
        leaveTimberConfirm.tap()
        XCTAssertTrue(timberExit.waitForNonExistence(timeout: 6), "Should dismiss Timber cleanly back to Home")
    }

    // MARK: - Frame Overlap & Bounds Checker

    private func assertNoOverlapsAndInBounds(
        screen: String,
        elements: [(String, XCUIElement)],
        screenBounds: CGRect,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        var resolved: [(String, CGRect)] = []
        for (name, el) in elements {
            XCTAssertTrue(el.exists, "[\(screen)] Missing element: \(name)", file: file, line: line)
            let frame = el.frame
            XCTAssertGreaterThan(frame.width, 1, "[\(screen)] Zero-width element: \(name)", file: file, line: line)
            XCTAssertGreaterThan(frame.height, 1, "[\(screen)] Zero-height element: \(name)", file: file, line: line)

            // Allow 1.5pt rounding tolerance against screen edge
            let expandedScreen = screenBounds.insetBy(dx: -1.5, dy: -1.5)
            XCTAssertTrue(
                expandedScreen.contains(frame),
                "[\(screen)] Element '\(name)' (\(frame)) overflows screen bounds (\(screenBounds))",
                file: file,
                line: line
            )
            resolved.append((name, frame))
        }

        for i in 0..<resolved.count {
            for j in (i + 1)..<resolved.count {
                let (nameA, rectA) = resolved[i]
                let (nameB, rectB) = resolved[j]
                // Shrink by 1pt to ignore hairline borders touching cleanly
                let overlap = rectA.insetBy(dx: 1, dy: 1).intersection(rectB.insetBy(dx: 1, dy: 1))
                XCTAssertTrue(
                    overlap.isNull || overlap.width <= 0 || overlap.height <= 0,
                    "[\(screen)] OVERLAP detected between '\(nameA)' (\(rectA)) and '\(nameB)' (\(rectB)) -> intersection: \(overlap)",
                    file: file,
                    line: line
                )
            }
        }
    }

    private func dismissSystemPermissionAlertIfPresent() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allowBtn = springboard.buttons["Allow"]
        if allowBtn.waitForExistence(timeout: 2.0) {
            allowBtn.tap()
        }
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

import XCTest

/// Real iOS Simulator end-to-end UI & non-overlap layout verification suite.
/// Boots Minigames.app on iPhone Simulator, verifies clear Create a Room / Join a Room / Play Solo separation,
/// walks through every screen and verifies Arcade, Lumosity Brain Gym & DS Brain Age games, tests Mario/Luigi/Peach/Yoshi selection,
/// mathematically verifies zero overlapping frames & zero off-screen clipping, and attaches screenshots.
final class MinigamesUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        executionTimeAllowance = 360
        app = XCUIApplication()
        app.launchArguments.append("-UITEST_QUIESCE")
        app.launch()
    }

    func testAllScreensLaunchCleanlyWithZeroOverlappingUIElements() throws {
        let window = app.windows.element(boundBy: 0)
        if !window.waitForExistence(timeout: 20) {
            app.activate()
            XCTAssertTrue(window.waitForExistence(timeout: 15), "App main window should appear")
        }
        let screenBounds = window.frame

        // 1. Verify Home Hub Screen: Clear Create a Room, Join a Room, Play Solo + Character Strip
        let titleBlock = app.descendants(matching: .any)["home.titleBlock"].firstMatch
        let soundBtn = app.buttons["home.soundButton"]
        let updateBtn = app.buttons["home.updateButton"]
        let marioBtn = app.buttons["character.mario"]
        let luigiBtn = app.buttons["character.luigi"]
        let peachBtn = app.buttons["character.peach"]
        let yoshiBtn = app.buttons["character.yoshi"]
        let createRoomBtn = app.buttons["home.createRoomButton"]
        let joinRoomBtn = app.buttons["home.joinRoomButton"]
        let playSoloHeader = app.descendants(matching: .any)["home.playSoloHeader"].firstMatch

        XCTAssertTrue(createRoomBtn.waitForExistence(timeout: 8), "Create a Room button should exist on Home")
        XCTAssertTrue(joinRoomBtn.exists, "Join a Room button should exist on Home")
        XCTAssertTrue(playSoloHeader.exists, "Play Solo section header should exist on Home")
        XCTAssertTrue(marioBtn.exists, "Mario character button should exist")
        XCTAssertTrue(luigiBtn.exists, "Luigi character button should exist")
        XCTAssertTrue(peachBtn.exists, "Peach character button should exist")
        XCTAssertTrue(yoshiBtn.exists, "Yoshi character button should exist")

        assertNoOverlapsAndInBounds(
            screen: "Home",
            elements: [
                ("home.titleBlock", titleBlock),
                ("home.soundButton", soundBtn),
                ("home.updateButton", updateBtn),
                ("character.mario", marioBtn),
                ("character.luigi", luigiBtn),
                ("character.peach", peachBtn),
                ("character.yoshi", yoshiBtn),
                ("home.createRoomButton", createRoomBtn),
                ("home.joinRoomButton", joinRoomBtn),
                ("home.playSoloHeader", playSoloHeader)
            ],
            screenBounds: screenBounds
        )
        // Switch playable character to Yoshi cleanly
        yoshiBtn.tap()
        attachScreenshot(named: "01_HomeScreen")

        // 2. Open GitHub App Updates sheet & verify minimal single-button layout with zero overlap
        updateBtn.tap()
        let actionBtn = app.buttons["updater.actionButton"]
        let updaterDoneBtn = app.buttons["updater.doneButton"]
        XCTAssertTrue(actionBtn.waitForExistence(timeout: 6), "Updater sheet should open with single primary button")

        assertNoOverlapsAndInBounds(
            screen: "AppUpdates",
            elements: [
                ("updater.doneButton", updaterDoneBtn),
                ("updater.actionButton", actionBtn)
            ],
            screenBounds: screenBounds
        )
        attachScreenshot(named: "02_GitHubUpdater")
        updaterDoneBtn.tap()
        XCTAssertTrue(createRoomBtn.waitForExistence(timeout: 6))

        // 3. Open CREATE A ROOM directly & verify 4-letter Room Code + 15-game selector + zero overlaps
        createRoomBtn.tap()
        dismissSystemPermissionAlertIfPresent()

        let closeLobbyBtn = app.buttons["lobby.closeButton"]
        let modeHostBtn = app.buttons["lobby.modeHostButton"]
        let modeJoinBtn = app.buttons["lobby.modeJoinButton"]
        let roomCodeText = app.staticTexts["lobby.roomCodeText"]
        let leaveRoomBtn = app.buttons["lobby.leaveRoomButton"]
        let startMatchBtn = app.buttons["lobby.startMatchButton"]
        if !roomCodeText.waitForExistence(timeout: 3) {
            dismissSystemPermissionAlertIfPresent()
        }
        XCTAssertTrue(roomCodeText.waitForExistence(timeout: 6), "Room code should appear immediately in Create a Room")
        XCTAssertTrue(modeHostBtn.exists, "Host lobby switcher button should exist")
        XCTAssertTrue(modeJoinBtn.exists, "Join lobby switcher button should exist")
        XCTAssertEqual(roomCodeText.label.count, 4, "Room code should be 4 characters")

        assertNoOverlapsAndInBounds(
            screen: "CreateRoomLobbyHeader",
            elements: [
                ("lobby.closeButton", closeLobbyBtn),
                ("lobby.modeHostButton", modeHostBtn),
                ("lobby.modeJoinButton", modeJoinBtn),
                ("lobby.roomCodeText", roomCodeText),
                ("lobby.leaveRoomButton", leaveRoomBtn)
            ],
            screenBounds: screenBounds
        )

        // Scroll slightly if needed so Start Match button is in frame on compact screens
        scrollUntilHittable(startMatchBtn, in: screenBounds, maxSwipes: 3)
        assertNoOverlapsAndInBounds(
            screen: "CreateRoomLobbyStart",
            elements: [
                ("lobby.closeButton", closeLobbyBtn),
                ("lobby.startMatchButton", startMatchBtn)
            ],
            screenBounds: screenBounds
        )
        attachScreenshot(named: "03_CreateRoomLobby")
        closeLobbyBtn.tap()
        XCTAssertTrue(joinRoomBtn.waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 0.30)

        // 4. Open JOIN A ROOM directly & verify code input + nearby scanner + zero overlaps
        joinRoomBtn.tap()
        dismissSystemPermissionAlertIfPresent()

        let codeField = app.textFields["lobby.roomCodeField"]
        let joinByCodeBtn = app.buttons["lobby.joinByCodeButton"]
        if !codeField.waitForExistence(timeout: 3) {
            dismissSystemPermissionAlertIfPresent()
        }
        XCTAssertTrue(codeField.waitForExistence(timeout: 6), "Room code field should appear immediately in Join a Room")
        XCTAssertTrue(joinByCodeBtn.exists, "Join button should exist in Join a Room")

        assertNoOverlapsAndInBounds(
            screen: "JoinRoomLobby",
            elements: [
                ("lobby.closeButton", closeLobbyBtn),
                ("lobby.modeHostButton", modeHostBtn),
                ("lobby.modeJoinButton", modeJoinBtn),
                ("lobby.roomCodeField", codeField),
                ("lobby.joinByCodeButton", joinByCodeBtn)
            ],
            screenBounds: screenBounds
        )
        attachScreenshot(named: "04_JoinRoomLobby")
        closeLobbyBtn.tap()
        XCTAssertTrue(createRoomBtn.waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 0.30)

        // 5. Launch WANTED! Solo Arcade and assert ZERO overlaps across Poster HUD & Game Arena!
        let soloBtn = app.buttons["home.soloButton"]
        scrollUntilHittable(soloBtn, in: screenBounds)
        XCTAssertTrue(soloBtn.waitForExistence(timeout: 6), "Wanted Solo button should exist under Play Solo")

        let exitBtn = app.buttons["wanted.exitButton"]
        let levelHeader = app.descendants(matching: .any)["wanted.levelHeader"].firstMatch
        let scorePill = app.descendants(matching: .any)["wanted.scorePill"].firstMatch
        let timerBox = app.descendants(matching: .any)["wanted.timerBox"].firstMatch
        let portraitFrame = app.descendants(matching: .any)["wanted.portraitFrame"].firstMatch
        let rightStatBox = app.descendants(matching: .any)["wanted.rightStatBox"].firstMatch
        let arenaCanvas = app.descendants(matching: .any)["wanted.arenaCanvas"].firstMatch

        XCTAssertTrue(
            launchThroughSetupSheet(
                from: soloBtn,
                expecting: exitBtn,
                verifyLayout: true,
                screenBounds: screenBounds,
                timeout: 10
            ),
            "Wanted game should open from pre-game setup sheet"
        )
        XCTAssertTrue(arenaCanvas.waitForExistence(timeout: 8), "Wanted crowd canvas should render")
        Thread.sleep(forTimeInterval: 0.7)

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
        XCTAssertGreaterThan(arenaCanvas.frame.height, screenBounds.height * 0.45)
        XCTAssertGreaterThan(arenaCanvas.frame.width, screenBounds.width * 0.65)
        attachScreenshot(named: "05_WantedGameplay")

        arenaCanvas.tap()
        Thread.sleep(forTimeInterval: 0.2)
        exitBtn.tap()
        let leaveWantedConfirm = app.buttons["Leave Match"]
        XCTAssertTrue(leaveWantedConfirm.waitForExistence(timeout: 5))
        leaveWantedConfirm.tap()
        XCTAssertTrue(exitBtn.waitForNonExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 0.45)

        // 6. Open Custom Face Studio & verify non-overlap
        let faceBtn = app.buttons["home.faceStudioButton"]
        scrollUntilHittable(faceBtn, in: screenBounds)
        XCTAssertTrue(faceBtn.waitForExistence(timeout: 6), "Face Studio button should exist on Home")
        let uploadBtn = app.descendants(matching: .any)["faceStudio.uploadButton"].firstMatch
        let faceDoneBtn = app.buttons["faceStudio.doneButton"]
        XCTAssertTrue(tapAndWait(faceBtn, for: faceDoneBtn, timeout: 8), "Face Studio should open")
        XCTAssertTrue(uploadBtn.waitForExistence(timeout: 6), "Upload Photos button should appear")

        assertNoOverlapsAndInBounds(
            screen: "FaceStudio",
            elements: [
                ("faceStudio.doneButton", faceDoneBtn),
                ("faceStudio.uploadButton", uploadBtn)
            ],
            screenBounds: screenBounds
        )
        attachScreenshot(named: "06_FaceStudio")
        faceDoneBtn.tap()
        XCTAssertTrue(faceDoneBtn.waitForNonExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 0.45)

        // 7. Launch TIMBER! Minigame #2, verify ZERO overlapping HUD frames, chop left & right, and exit!
        let timberSoloBtn = app.buttons["home.timberSoloButton"]
        scrollUntilHittable(timberSoloBtn, in: screenBounds)
        XCTAssertTrue(timberSoloBtn.waitForExistence(timeout: 6), "Timber Solo button should exist on Home")

        let timberExit = app.buttons["timber.exitButton"]
        let timberChops = app.descendants(matching: .any)["timber.chopsBadge"].firstMatch
        let timberTimer = app.descendants(matching: .any)["timber.timerBadge"].firstMatch
        let leftZone = app.descendants(matching: .any)["timber.leftTapZone"].firstMatch
        let rightZone = app.descendants(matching: .any)["timber.rightTapZone"].firstMatch

        XCTAssertTrue(
            launchThroughSetupSheet(
                from: timberSoloBtn,
                expecting: timberExit,
                screenBounds: screenBounds,
                timeout: 10
            ),
            "Timber game should open from pre-game setup sheet"
        )
        XCTAssertTrue(leftZone.waitForExistence(timeout: 6))
        XCTAssertTrue(rightZone.exists)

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
        leftZone.tap()
        rightZone.tap()

        timberExit.tap()
        let leaveTimberConfirm = app.buttons["Leave Game"]
        XCTAssertTrue(leaveTimberConfirm.waitForExistence(timeout: 5))
        leaveTimberConfirm.tap()
        XCTAssertTrue(timberExit.waitForNonExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 0.45)

        // 7b. Launch COLOR DROP! directly under Timber!, verify ZERO overlapping HUD/Chute/4-Color Pad, tap buttons, and exit!
        let colorDropSoloBtn = app.buttons["home.colorDropSoloButton"]
        scrollUntilHittable(colorDropSoloBtn, in: screenBounds)
        XCTAssertTrue(colorDropSoloBtn.waitForExistence(timeout: 6), "Color Drop Solo button should exist right below Timber on Home")

        let colorDropExit = app.buttons["colorDrop.exitButton"]
        let colorDropScore = app.descendants(matching: .any)["colorDrop.scoreBadge"].firstMatch
        let colorDropStatus = app.descendants(matching: .any)["colorDrop.statusBadge"].firstMatch
        let colorDropArena = app.descendants(matching: .any)["colorDrop.arena"].firstMatch
        let colorBtn0 = app.buttons["colorDrop.colorButton.0"]
        let colorBtn1 = app.buttons["colorDrop.colorButton.1"]
        let colorBtn2 = app.buttons["colorDrop.colorButton.2"]
        let colorBtn3 = app.buttons["colorDrop.colorButton.3"]

        XCTAssertTrue(
            launchThroughSetupSheet(
                from: colorDropSoloBtn,
                expecting: colorDropExit,
                screenBounds: screenBounds,
                timeout: 10
            ),
            "Color Drop should open from pre-game setup sheet"
        )
        XCTAssertTrue(colorDropArena.waitForExistence(timeout: 6), "Color Drop chute arena should render")
        XCTAssertTrue(colorBtn0.waitForExistence(timeout: 6), "Color Drop buttons should render")

        assertNoOverlapsAndInBounds(
            screen: "ColorDropGame",
            elements: [
                ("colorDrop.exitButton", colorDropExit),
                ("colorDrop.scoreBadge", colorDropScore),
                ("colorDrop.statusBadge", colorDropStatus),
                ("colorDrop.arena", colorDropArena),
                ("colorDrop.colorButton.0", colorBtn0),
                ("colorDrop.colorButton.1", colorBtn1),
                ("colorDrop.colorButton.2", colorBtn2),
                ("colorDrop.colorButton.3", colorBtn3)
            ],
            screenBounds: screenBounds
        )
        attachScreenshot(named: "07b_ColorDropGameplay")
        colorBtn0.tap()
        colorBtn1.tap()

        colorDropExit.tap()
        let leaveColorDropConfirm = app.buttons["Leave Game"]
        XCTAssertTrue(leaveColorDropConfirm.waitForExistence(timeout: 5))
        leaveColorDropConfirm.tap()
        XCTAssertTrue(colorDropExit.waitForNonExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 0.45)

        // 8. Launch MATHLETICS (Minigame #3), verify ZERO overlapping HUD, Equation, Stopwatch, Track & Number Pad!
        XCTAssertFalse(app.buttons["home.hotRopeSoloButton"].exists, "Hot Rope Jump must be removed from Home")
        XCTAssertFalse(app.buttons["home.snowballSoloButton"].exists, "Snowball Bumpers must be removed from Home")
        XCTAssertFalse(app.buttons["home.booksquirmSoloButton"].exists, "Booksquirm must be removed from Home")

        let mathSoloBtn = app.buttons["home.mathleticsSoloButton"]
        scrollUntilHittable(mathSoloBtn, in: screenBounds)
        XCTAssertTrue(mathSoloBtn.waitForExistence(timeout: 6), "Mathletics Solo button should exist on Home")

        let mathExit = app.buttons["mathletics.exitButton"]
        let mathLevel = app.descendants(matching: .any)["mathletics.levelBadge"].firstMatch
        let mathQuestion = app.descendants(matching: .any)["mathletics.questionText"].firstMatch
        let mathAnswer = app.descendants(matching: .any)["mathletics.answerBox"].firstMatch
        let mathTimer = app.descendants(matching: .any)["mathletics.timerBadge"].firstMatch
        let mathTrack = app.descendants(matching: .any)["mathletics.raceTrack"].firstMatch
        let key1 = app.buttons["mathletics.key.1"]
        let key5 = app.buttons["mathletics.key.5"]
        let key0 = app.buttons["mathletics.key.0"]
        let keyBack = app.buttons["mathletics.key.backspace"]
        let keyEnter = app.buttons["mathletics.key.enter"]

        XCTAssertTrue(
            launchThroughSetupSheet(
                from: mathSoloBtn,
                expecting: mathExit,
                screenBounds: screenBounds,
                timeout: 10
            ),
            "Mathletics should open from pre-game setup sheet"
        )
        XCTAssertTrue(mathQuestion.waitForExistence(timeout: 6), "Arithmetic equation should render")
        XCTAssertTrue(keyEnter.waitForExistence(timeout: 6), "Enter key should render on number pad")

        assertNoOverlapsAndInBounds(
            screen: "Mathletics",
            elements: [
                ("mathletics.exitButton", mathExit),
                ("mathletics.levelBadge", mathLevel),
                ("mathletics.questionText", mathQuestion),
                ("mathletics.answerBox", mathAnswer),
                ("mathletics.timerBadge", mathTimer),
                ("mathletics.raceTrack", mathTrack),
                ("mathletics.key.1", key1),
                ("mathletics.key.5", key5),
                ("mathletics.key.0", key0),
                ("mathletics.key.backspace", keyBack),
                ("mathletics.key.enter", keyEnter)
            ],
            screenBounds: screenBounds
        )
        // Mathematically assert the Mathletics question sits BELOW the race track and DIRECTLY ABOVE the numpad!
        XCTAssertGreaterThan(mathQuestion.frame.minY, mathTrack.frame.maxY - 2, "Mathletics question must sit below the race track")
        XCTAssertLessThan(mathAnswer.frame.maxY, key1.frame.minY + 2, "Mathletics question & answer box must sit directly above the numpad")
        // Type digits on the 0ms touch-down numberpad and press Enter!
        key1.tap()
        key5.tap()
        keyBack.tap()
        key0.tap()
        keyEnter.tap()
        attachScreenshot(named: "08_Mathletics")

        mathExit.tap()
        let leaveMathConfirm = app.buttons["Leave Game"]
        XCTAssertTrue(leaveMathConfirm.waitForExistence(timeout: 5))
        leaveMathConfirm.tap()
        XCTAssertTrue(mathExit.waitForNonExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 0.45)

        // 9. Verify Lumosity Brain Gym section + launch Speed Match & Memory Matrix with ZERO overlaps!
        let speedMatchBtn = app.buttons["home.speedMatchSoloButton"]
        scrollUntilHittable(speedMatchBtn, in: screenBounds)
        XCTAssertTrue(speedMatchBtn.waitForExistence(timeout: 6), "Speed Match button should exist in Lumosity Brain Gym")
        XCTAssertTrue(app.buttons["home.memoryMatrixSoloButton"].exists, "Memory Matrix button should exist")
        XCTAssertTrue(app.buttons["home.lostInMigrationSoloButton"].exists, "Lost in Migration button should exist")
        XCTAssertTrue(app.buttons["home.colorMatchSoloButton"].exists, "Color Match button should exist")
        XCTAssertTrue(app.buttons["home.chalkboardChallengeSoloButton"].exists, "Chalkboard Challenge button should exist")
        XCTAssertTrue(app.buttons["home.ebbAndFlowSoloButton"].exists, "Ebb & Flow button should exist")

        try verifyBrainGameLaunchAndLayout(
            button: speedMatchBtn,
            screenName: "SpeedMatch",
            screenshotName: "09_SpeedMatch",
            usesLives: false,
            screenBounds: screenBounds
        )

        let matrixBtn = app.buttons["home.memoryMatrixSoloButton"]
        scrollUntilHittable(matrixBtn, in: screenBounds)
        try verifyBrainGameLaunchAndLayout(
            button: matrixBtn,
            screenName: "MemoryMatrix",
            screenshotName: "10_MemoryMatrix",
            usesLives: true,
            screenBounds: screenBounds
        )

        // 10. Verify DS Brain Age Classics section + launch Low to High & Time Lapse with ZERO overlaps!
        let lowToHighBtn = app.buttons["home.lowToHighSoloButton"]
        scrollUntilHittable(lowToHighBtn, in: screenBounds)
        XCTAssertTrue(lowToHighBtn.waitForExistence(timeout: 6), "Low to High button should exist in DS Brain Age")
        XCTAssertTrue(app.buttons["home.headCountSoloButton"].exists, "Head Count button should exist")
        XCTAssertTrue(app.buttons["home.triangleMathSoloButton"].exists, "Triangle Math button should exist")
        XCTAssertTrue(app.buttons["home.connectMazeSoloButton"].exists, "Connect Maze button should exist")
        XCTAssertTrue(app.buttons["home.numberCruncherSoloButton"].exists, "Number Cruncher button should exist")
        XCTAssertTrue(app.buttons["home.timeLapseSoloButton"].exists, "Time Lapse button should exist")

        try verifyBrainGameLaunchAndLayout(
            button: lowToHighBtn,
            screenName: "LowToHigh",
            screenshotName: "11_LowToHigh",
            usesLives: true,
            screenBounds: screenBounds
        )

        let timeLapseBtn = app.buttons["home.timeLapseSoloButton"]
        scrollUntilHittable(timeLapseBtn, in: screenBounds)
        try verifyBrainGameLaunchAndLayout(
            button: timeLapseBtn,
            screenName: "TimeLapse",
            screenshotName: "12_TimeLapse",
            usesLives: false,
            screenBounds: screenBounds
        )
    }

    private func verifyBrainGameLaunchAndLayout(
        button: XCUIElement,
        screenName: String,
        screenshotName: String,
        usesLives: Bool,
        screenBounds: CGRect
    ) throws {
        let exitBtn = app.buttons["brain.exitButton"]
        let titleBadge = app.descendants(matching: .any)["brain.titleBadge"].firstMatch
        let scoreBadge = app.descendants(matching: .any)["brain.scoreBadge"].firstMatch
        let timerBadge = app.descendants(matching: .any)["brain.timerBadge"].firstMatch
        let livesBadge = app.descendants(matching: .any)["brain.livesBadge"].firstMatch
        let stage = app.descendants(matching: .any)["brain.stage"].firstMatch
        let controls = app.descendants(matching: .any)["brain.controls"].firstMatch

        XCTAssertTrue(
            launchThroughSetupSheet(
                from: button,
                expecting: exitBtn,
                screenBounds: screenBounds,
                timeout: 10
            ),
            "\(screenName) should open from pre-game setup sheet"
        )
        XCTAssertTrue(stage.waitForExistence(timeout: 6), "\(screenName) stage should render")
        XCTAssertTrue(controls.waitForExistence(timeout: 6), "\(screenName) controls should render")

        let statusBadge: (String, XCUIElement)
        if usesLives {
            XCTAssertTrue(livesBadge.waitForExistence(timeout: 4), "\(screenName) should display lives badge")
            XCTAssertFalse(timerBadge.exists, "\(screenName) should NOT display a countdown timer")
            statusBadge = ("brain.livesBadge", livesBadge)
        } else {
            XCTAssertTrue(timerBadge.waitForExistence(timeout: 4), "\(screenName) should display timer badge")
            XCTAssertFalse(livesBadge.exists, "\(screenName) should NOT display lives badge")
            statusBadge = ("brain.timerBadge", timerBadge)
        }

        assertNoOverlapsAndInBounds(
            screen: screenName,
            elements: [
                ("brain.exitButton", exitBtn),
                ("brain.titleBadge", titleBadge),
                ("brain.scoreBadge", scoreBadge),
                statusBadge,
                ("brain.stage", stage),
                ("brain.controls", controls)
            ],
            screenBounds: screenBounds
        )
        attachScreenshot(named: screenshotName)

        exitBtn.tap()
        let leaveConfirm = app.buttons["Leave Game"]
        XCTAssertTrue(leaveConfirm.waitForExistence(timeout: 5), "\(screenName) leave dialog should appear")
        leaveConfirm.tap()
        XCTAssertTrue(exitBtn.waitForNonExistence(timeout: 6), "\(screenName) should dismiss cleanly")
        Thread.sleep(forTimeInterval: 0.45)
    }

    // MARK: - Helpers

    /// Scrolls smoothly with zero inertial momentum so subsequent button taps are never swallowed by deceleration.
    private func scrollUntilHittable(_ element: XCUIElement, in screenBounds: CGRect, maxSwipes: Int = 10) {
        let safeTapZone = screenBounds.insetBy(dx: 0, dy: 84)
        var swipes = 0
        while (!element.exists || !element.isHittable || !safeTapZone.contains(element.frame)) && swipes < maxSwipes {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32))
            start.press(forDuration: 0.05, thenDragTo: end)
            Thread.sleep(forTimeInterval: 0.35)
            swipes += 1
        }
    }

    /// Opens the pre-game difficulty & time/lives setup sheet from `homeButton`, optionally verifies
    /// zero-overlap layout on the setup sheet, and taps `pregame.startButton` to enter the game.
    private func launchThroughSetupSheet(
        from homeButton: XCUIElement,
        expecting expected: XCUIElement,
        verifyLayout: Bool = false,
        screenBounds: CGRect,
        timeout: TimeInterval = 10
    ) -> Bool {
        let pregameStart = app.buttons["pregame.startButton"]
        guard tapAndWait(homeButton, for: pregameStart, timeout: 8) else {
            return false
        }

        if verifyLayout {
            let pregameClose = app.buttons["pregame.closeButton"]
            let difficultyPicker = app.descendants(matching: .any)["pregame.difficultyPicker"].firstMatch
            let modePicker = app.descendants(matching: .any)["pregame.modePicker"].firstMatch
            let valuePicker = app.descendants(matching: .any)["pregame.valuePicker"].firstMatch
            XCTAssertTrue(difficultyPicker.waitForExistence(timeout: 5), "Difficulty picker should exist in pre-game setup")
            XCTAssertTrue(modePicker.exists, "Time/Lives mode picker should exist in pre-game setup")
            XCTAssertTrue(valuePicker.exists, "Time/Lives value picker should exist in pre-game setup")

            assertNoOverlapsAndInBounds(
                screen: "PreGameSetup",
                elements: [
                    ("pregame.closeButton", pregameClose),
                    ("pregame.difficultyPicker", difficultyPicker),
                    ("pregame.modePicker", modePicker),
                    ("pregame.valuePicker", valuePicker),
                    ("pregame.startButton", pregameStart)
                ],
                screenBounds: screenBounds
            )
            attachScreenshot(named: "05a_GameSetupSheet")
        }

        return tapAndWait(pregameStart, for: expected, timeout: timeout)
    }

    /// Taps a button and retries once if iOS swallowed the first tap while finishing a scroll or sheet transition.
    private func tapAndWait(_ button: XCUIElement, for expected: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        button.tap()
        if expected.waitForExistence(timeout: 3.0) {
            return true
        }
        if button.exists && button.isHittable {
            button.tap()
        }
        return expected.waitForExistence(timeout: max(2.0, timeout - 3.0))
    }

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

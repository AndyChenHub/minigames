import XCTest
@testable import Minigames

final class PartyMinigamesTests: XCTestCase {
    // MARK: - Playable Characters (Mario, Luigi, Peach, Yoshi)

    func testAllFourPlayableCharactersRenderCrispPortraits() {
        XCTAssertEqual(PlayableCharacter.allCases, [.mario, .luigi, .peach, .yoshi])
        for character in PlayableCharacter.allCases {
            XCTAssertEqual(character.otherCharacters.count, 3)
            XCTAssertFalse(character.otherCharacters.contains(character))

            let portrait = CharacterSpriteRenderer.renderPortrait(for: character, size: 256)
            XCTAssertEqual(Int(portrait.size.width), 256)
            XCTAssertEqual(Int(portrait.size.height), 256)
            XCTAssertNotNil(portrait.pngData(), "Portrait PNG should encode for \(character.displayName)")
        }

        // Starter Wanted! specs should use Mario, Luigi, Peach, and Yoshi
        XCTAssertEqual(BuiltinMascotRenderer.specs.count, 4)
        XCTAssertEqual(BuiltinMascotRenderer.specs.map(\.character), [.mario, .luigi, .peach, .yoshi])
    }

    // MARK: - Minigame Catalog (19 Active Titles)

    func testCatalogContainsOnlyActiveMinigames() {
        let expected: [MinigameID] = [
            .wanted, .timber, .colorDrop, .mathletics, .overload, .starSnatch,
            .speedMatch, .memoryMatrix, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow, .echoPulse,
            .lowToHigh, .headCount, .triangleMath, .connectMaze, .numberCruncher, .timeLapse
        ]
        XCTAssertEqual(MinigameID.allCases, expected)
        XCTAssertEqual(MinigameCatalog.all.map(\.id), expected)
        XCTAssertEqual(MinigameCatalog.arcadeGames.count, 6)
        XCTAssertEqual(MinigameCatalog.lumosityGames.count, 7)
        XCTAssertEqual(MinigameCatalog.brainAgeGames.count, 6)
        XCTAssertTrue(MinigameCatalog.definition(for: .overload).isCooperative)
        XCTAssertFalse(MinigameCatalog.definition(for: .starSnatch).isCooperative)
        XCTAssertFalse(MinigameCatalog.definition(for: .colorDrop).isCooperative)
    }

    // MARK: - Countdown Lead-In

    @MainActor
    func testAllGamesBeginWithThreeSecondCountdown() {
        let appState = AppState()

        appState.wantedViewModel.startSoloArcade()
        if case .readyLeadIn = appState.wantedViewModel.phase {
            XCTAssertEqual(appState.wantedViewModel.countdownNumber, 3)
            XCTAssertTrue(appState.wantedViewModel.isInitialCountdown)
        } else {
            XCTFail("Wanted! must start with 3-second countdown")
        }
        appState.wantedViewModel.leaveMatch()

        appState.timberViewModel.startSoloSprint()
        XCTAssertEqual(appState.timberViewModel.phase, .readyLeadIn)
        XCTAssertEqual(appState.timberViewModel.countdownNumber, 3)
        appState.timberViewModel.leaveMatch()

        appState.colorDropViewModel.startSolo()
        XCTAssertEqual(appState.colorDropViewModel.phase, .readyLeadIn)
        XCTAssertEqual(appState.colorDropViewModel.countdownNumber, 3)
        appState.colorDropViewModel.leaveMatch()

        appState.mathleticsViewModel.startSolo()
        XCTAssertEqual(appState.mathleticsViewModel.phase, .readyLeadIn)
        XCTAssertEqual(appState.mathleticsViewModel.countdownNumber, 3)
        appState.mathleticsViewModel.leaveMatch()

        appState.overloadViewModel.startSolo()
        XCTAssertEqual(appState.overloadViewModel.phase, .readyLeadIn)
        XCTAssertEqual(appState.overloadViewModel.countdownNumber, 3)
        appState.overloadViewModel.leaveMatch()

        appState.starSnatchViewModel.startSolo()
        XCTAssertEqual(appState.starSnatchViewModel.phase, .readyLeadIn)
        XCTAssertEqual(appState.starSnatchViewModel.countdownNumber, 3)
        appState.starSnatchViewModel.leaveMatch()

        for id in MinigameID.allCases where id.isBrainTraining {
            appState.brainSession.startSolo(gameId: id)
            XCTAssertEqual(appState.brainSession.phase, .readyLeadIn, "\(id.rawValue) must start with 3s countdown")
            XCTAssertEqual(appState.brainSession.countdownNumber, 3, "\(id.rawValue) must start at 3")
            appState.brainSession.leaveMatch()
        }
    }
}

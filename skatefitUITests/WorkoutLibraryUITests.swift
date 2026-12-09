import XCTest

final class WorkoutLibraryUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testFavoritesSurviveRelaunchAndCanBeRemoved() {
        let app = launchLibrary(suite: "favorites")
        let favorite = app.buttons["favorite-id:ui-pop-power"]
        XCTAssertTrue(favorite.waitForExistence(timeout: 5))
        favorite.tap()

        app.segmentedControls["workout-collection"].buttons["Favorites"].tap()
        XCTAssertTrue(app.staticTexts["Pop Power"].exists)
        XCTAssertFalse(app.staticTexts["Core & Stability"].exists)
        capture(app, name: "Saved favorite workout")

        app.terminate()
        app.launchArguments = ["-UITestWorkoutLibrary"]
        app.launch()
        app.segmentedControls["workout-collection"].buttons["Favorites"].tap()
        XCTAssertTrue(favorite.waitForExistence(timeout: 5))
        XCTAssertEqual(favorite.label, "Remove Pop Power from favorites")
        favorite.tap()
        XCTAssertTrue(app.staticTexts["No favorites yet"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testBodyAndGoalFiltersCombineAndClear() {
        let app = launchLibrary(suite: "filters")
        XCTAssertTrue(app.buttons["workout-filters"].waitForExistence(timeout: 5))
        app.buttons["workout-filters"].tap()
        app.buttons["body-part-core"].tap()
        app.buttons["body-part-legs"].tap()

        let manuals = app.buttons["training-goal-manuals"]
        if !manuals.isHittable { app.swipeUp() }
        manuals.tap()
        app.buttons["done-workout-filters"].tap()

        XCTAssertTrue(app.staticTexts["Core & Stability"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Pop Power"].exists)
        capture(app, name: "Body part and training goal filters")

        let search = app.textFields["workout-search"]
        search.tap()
        search.typeText("Pop")
        XCTAssertTrue(app.staticTexts["No matching workouts"].waitForExistence(timeout: 3))

        app.buttons["clear-workout-filters"].tap()
        XCTAssertTrue(app.staticTexts["Pop Power"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Core & Stability"].exists)
    }

    @MainActor
    func testPlaylistCreationEditingAndPersistence() {
        let app = launchLibrary(suite: "playlists")
        let addToPlaylist = app.buttons["playlist-add-id:ui-pop-power"]
        XCTAssertTrue(addToPlaylist.waitForExistence(timeout: 5))
        addToPlaylist.tap()

        let nameField = app.textFields["new-playlist-name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 3))
        nameField.tap()
        nameField.typeText("Morning Routine")
        app.buttons["create-playlist-and-add"].tap()

        app.buttons["workout-playlists"].tap()
        let playlist = app.staticTexts["Morning Routine"]
        XCTAssertTrue(playlist.waitForExistence(timeout: 3))
        playlist.tap()

        let popEntry = app.buttons["playlist-entry-id:ui-pop-power"]
        XCTAssertTrue(popEntry.waitForExistence(timeout: 3))
        app.buttons["add-playlist-workouts"].tap()
        app.buttons["playlist-picker-id:ui-core-stability"].tap()
        app.buttons["Done"].tap()

        let coreEntry = app.buttons["playlist-entry-id:ui-core-stability"]
        XCTAssertTrue(coreEntry.waitForExistence(timeout: 3))

        app.buttons["edit-playlist"].tap()
        let reorderButtons = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Reorder"))
        XCTAssertTrue(reorderButtons.firstMatch.waitForExistence(timeout: 3))
        XCTAssertEqual(reorderButtons.count, 2)
        let firstHandle = reorderButtons.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
        let secondHandle = reorderButtons.element(boundBy: 1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        secondHandle.press(forDuration: 0.5, thenDragTo: firstHandle)
        app.buttons["edit-playlist"].tap()
        XCTAssertLessThan(coreEntry.frame.minY, popEntry.frame.minY)
        capture(app, name: "Custom ordered workout playlist")

        app.terminate()
        app.launchArguments = ["-UITestWorkoutLibrary"]
        app.launch()
        app.buttons["workout-playlists"].tap()
        app.staticTexts["Morning Routine"].tap()
        XCTAssertTrue(popEntry.waitForExistence(timeout: 3))
        XCTAssertTrue(coreEntry.exists)
        XCTAssertLessThan(coreEntry.frame.minY, popEntry.frame.minY)

        coreEntry.swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertFalse(coreEntry.exists)
        XCTAssertTrue(popEntry.exists)

        app.buttons["playlist-actions"].tap()
        app.buttons["Rename Playlist"].tap()
        let rename = app.textFields["playlist-name-field"]
        XCTAssertTrue(rename.waitForExistence(timeout: 3))
        rename.tap()
        rename.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Morning Routine".count) + "Before Skating")
        app.buttons["save-playlist-name"].tap()
        XCTAssertTrue(app.navigationBars["Before Skating"].waitForExistence(timeout: 3))

        app.buttons["playlist-actions"].tap()
        app.buttons["Delete Playlist"].tap()
        app.alerts["Delete Playlist?"].buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["create-first-playlist"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func launchLibrary(suite: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestWorkoutLibrary", "-ResetWorkoutLibrary"]
        app.launchEnvironment["UITEST_LIBRARY_SUITE"] = suite
        app.launch()
        return app
    }

    @MainActor
    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

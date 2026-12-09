import XCTest

final class WorkoutSessionUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    func testTrackedSessionPausesForInstructionsAndBackgroundThenPersistsOnlyAfterConfirmation() {
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-UITestWorkoutLibrary", "-ResetWorkoutLibrary"]
        app.launchEnvironment["UITEST_LIBRARY_SUITE"] = "sessions-" + UUID().uuidString
        app.launch()
        XCTAssertTrue(app.staticTexts["Pop Power"].waitForExistence(timeout: 5))
        // Workout cards open details through their difficulty links.
        let beginner = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Difficulty: Beginner")).firstMatch
        XCTAssertTrue(beginner.waitForExistence(timeout: 5), app.debugDescription)
        beginner.tap()
        let start = app.buttons["start-workout"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        let timer = app.descendants(matching: .any).matching(identifier: "session-elapsed-time").firstMatch
        let pause = app.buttons["pause-resume-session"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        XCTAssertEqual(pause.label, "Pause")

        app.buttons["show-exercise-instructions"].tap()
        XCTAssertTrue(app.buttons["Close exercise details"].waitForExistence(timeout: 3))
        app.buttons["Close exercise details"].tap()
        XCTAssertEqual(pause.label, "Resume")
        pause.tap()
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        XCTAssertEqual(pause.label, "Resume")
        pause.tap()
        // Wait for a measured second without deriving completion from videos.
        let elapsed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            timer.exists && !timer.label.contains("0:00")
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [elapsed], timeout: 5), .completed)
        app.buttons["finish-workout"].tap()
        XCTAssertTrue(app.buttons["confirm-save-workout"].waitForExistence(timeout: 3))
        let summary = XCTAttachment(screenshot: app.screenshot())
        summary.name = "Explicit active-time session confirmation"
        summary.lifetime = .keepAlways
        add(summary)
        app.buttons["confirm-save-workout"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["workout-more"].tap()
        let historyAction = app.descendants(matching: .any).matching(identifier: "workout-history").firstMatch
        XCTAssertTrue(historyAction.waitForExistence(timeout: 3))
        historyAction.tap()
        let confirmedHistory = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Activity confirmed by you")).firstMatch
        XCTAssertTrue(confirmedHistory.waitForExistence(timeout: 3))
        let exportHealth = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "export-health-")).firstMatch
        XCTAssertTrue(exportHealth.exists)

        app.terminate()
        app.launchArguments = ["-UITestWorkoutLibrary"]
        app.launch()
        app.buttons["workout-more"].tap()
        XCTAssertTrue(historyAction.waitForExistence(timeout: 3))
        historyAction.tap()
        XCTAssertTrue(confirmedHistory.waitForExistence(timeout: 3))
        XCTAssertTrue(exportHealth.exists)
    }
}

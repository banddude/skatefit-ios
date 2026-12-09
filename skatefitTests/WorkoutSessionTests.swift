import XCTest
@testable import skatefit

final class WorkoutSessionTests: XCTestCase {
    @MainActor
    func testOnlyActiveIntervalsCountAndClockChangesCannotInflateTime() throws {
        let clock = FakeSessionClock()
        let recorder = makeRecorder(clock)
        recorder.start()
        clock.advance(20)
        recorder.pause()
        clock.advance(300)
        clock.wall = clock.wall.addingTimeInterval(-86_400)
        XCTAssertEqual(recorder.activeSeconds, 20)
        recorder.resume()
        clock.advance(12)
        recorder.prepareToFinish()
        clock.advance(120)
        let record = try recorder.recordForConfirmation()
        XCTAssertEqual(record.activeSeconds, 32)
        XCTAssertEqual(record.endedAt.timeIntervalSince(record.startedAt), 332, accuracy: 0.001)
        XCTAssertEqual(record.pauseIntervals.count, 1)
        XCTAssertEqual(record.pauseIntervals[0].duration, 300, accuracy: 0.001)
        XCTAssertTrue(record.isValid)
    }

    @MainActor
    func testStartPauseResumeAndFinishAreIdempotentAndConfirmationTimeIsExcluded() throws {
        let clock = FakeSessionClock()
        let recorder = makeRecorder(clock)
        recorder.start()
        clock.advance(5)
        recorder.start()
        recorder.resume()
        recorder.pause()
        recorder.pause()
        clock.advance(10)
        recorder.resume()
        recorder.resume()
        clock.advance(7)
        recorder.prepareToFinish()
        let record = try recorder.recordForConfirmation()
        clock.advance(100)
        XCTAssertEqual(try recorder.recordForConfirmation(), record)
        XCTAssertEqual(record.activeSeconds, 12)
        recorder.markSaved()
        recorder.resume()
        XCTAssertEqual(recorder.state, .finished)
        XCTAssertThrowsError(try recorder.recordForConfirmation())
    }

    @MainActor
    func testPreviewOrDiscardedSessionCannotBeSavedAndZeroTimeIsRejected() {
        let clock = FakeSessionClock()
        let recorder = makeRecorder(clock)
        clock.advance(500)
        XCTAssertEqual(recorder.activeSeconds, 0)
        XCTAssertThrowsError(try recorder.recordForConfirmation())
        recorder.start()
        recorder.prepareToFinish()
        XCTAssertThrowsError(try recorder.recordForConfirmation())
        recorder.resume()
        clock.advance(20)
        recorder.discard()
        XCTAssertThrowsError(try recorder.recordForConfirmation())
    }

    @MainActor
    func testHistorySurvivesRelaunchWithFractionalActiveIntervalsAndDuplicateSaveIsIdempotent() throws {
        let clock = FakeSessionClock()
        let recorder = makeRecorder(clock)
        recorder.start()
        clock.advance(5.325)
        recorder.pause()
        clock.advance(7.635)
        recorder.resume()
        clock.advance(11.521)
        recorder.prepareToFinish()
        let record = try recorder.recordForConfirmation()
        let storage = MemorySessionStorage()
        let history = WorkoutSessionHistory(storage: storage)
        try history.save(record)
        try history.save(record)
        let reloaded = WorkoutSessionHistory(storage: storage)
        XCTAssertNil(reloaded.loadError)
        XCTAssertEqual(reloaded.sessions.count, 1)
        XCTAssertEqual(reloaded.sessions.first, record)
        XCTAssertEqual(record.activeSeconds, 16)
    }

    @MainActor
    func testFailedWriteKeepsExistingHistoryAndCallerCanRetrySameRecord() throws {
        let storage = MemorySessionStorage()
        let history = WorkoutSessionHistory(storage: storage)
        let record = sessionFixture()
        storage.failWrites = true
        XCTAssertThrowsError(try history.save(record))
        XCTAssertTrue(history.sessions.isEmpty)
        storage.failWrites = false
        try history.save(record)
        XCTAssertEqual(history.sessions, [record])
    }

    @MainActor
    func testUnreadableHistoryIsNotOverwrittenBySaveOrDelete() {
        let storage = MemorySessionStorage()
        storage.data = Data("not valid history".utf8)
        let original = storage.data
        let history = WorkoutSessionHistory(storage: storage)
        XCTAssertNotNil(history.loadError)
        XCTAssertThrowsError(try history.save(sessionFixture()))
        XCTAssertThrowsError(try history.remove(UUID()))
        XCTAssertEqual(storage.data, original)
        XCTAssertEqual(storage.writes, 0)
    }

    @MainActor
    func testInvalidTimingsAndConflictingIdentifiersCannotReplaceValidSession() throws {
        let storage = MemorySessionStorage()
        let history = WorkoutSessionHistory(storage: storage)
        let original = sessionFixture()
        try history.save(original)
        let conflicting = WorkoutSessionRecord(
            id: original.id, workoutID: "name:different", workoutName: "Different",
            difficulty: "beginner", startedAt: original.startedAt, endedAt: original.endedAt,
            activeSeconds: original.activeSeconds, activeIntervals: original.activeIntervals
        )
        XCTAssertThrowsError(try history.save(conflicting))
        let invalid = WorkoutSessionRecord(
            id: UUID(), workoutID: "name:invalid", workoutName: "Invalid",
            difficulty: "advanced", startedAt: original.startedAt, endedAt: original.endedAt,
            activeSeconds: 3_000, activeIntervals: original.activeIntervals
        )
        XCTAssertFalse(invalid.isValid)
        XCTAssertThrowsError(try history.save(invalid))
        XCTAssertEqual(history.sessions, [original])
    }

    @MainActor
    func testFileStorageUsesAtomicPersistenceAndCanReloadAndDelete() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = FileWorkoutSessionStorage(fileURL: directory.appendingPathComponent("history.json"))
        let history = WorkoutSessionHistory(storage: storage)
        let record = sessionFixture()
        try history.save(record)
        let reloaded = WorkoutSessionHistory(storage: storage)
        XCTAssertEqual(reloaded.sessions, [record])
        try reloaded.remove(record.id)
        XCTAssertTrue(WorkoutSessionHistory(storage: storage).sessions.isEmpty)
    }

    func testDurationFormattingUsesRecordedSecondsWithoutRoundingToCatalogMinutes() {
        XCTAssertEqual(WorkoutSessionRecord.durationText(seconds: 65), "1:05")
        XCTAssertEqual(WorkoutSessionRecord.durationText(seconds: 3_661), "1:01:01")
        XCTAssertEqual(WorkoutSessionRecord.durationText(seconds: -10), "0:00")
    }

    func testFractionalIntervalCannotBeRoundedUpByStoredHistory() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let invalid = WorkoutSessionRecord(
            id: UUID(), workoutID: "name:test", workoutName: "Test", difficulty: "beginner",
            startedAt: start, endedAt: start.addingTimeInterval(10), activeSeconds: 1,
            activeIntervals: [DateInterval(start: start, duration: 0.2)]
        )
        XCTAssertFalse(invalid.isValid)
    }

    @MainActor
    private func makeRecorder(_ clock: FakeSessionClock) -> WorkoutSessionRecorder {
        WorkoutSessionRecorder(workoutID: "name:test", workoutName: "Test Workout", difficulty: .beginner,
                               wallClock: { clock.wall }, uptime: { clock.tick })
    }
}

final class FakeSessionClock {
    var wall = Date(timeIntervalSince1970: 1_700_000_000)
    var tick: TimeInterval = 10_000
    func advance(_ seconds: TimeInterval) { tick += seconds; wall = wall.addingTimeInterval(seconds) }
}

final class MemorySessionStorage: WorkoutSessionStorage {
    var data: Data?
    var failWrites = false
    var failOnWrite: Int?
    var writes = 0
    func read() throws -> Data? { data }
    func write(_ data: Data) throws {
        writes += 1
        if failWrites || failOnWrite == writes { throw CocoaError(.fileWriteNoPermission) }
        self.data = data
    }
}

func sessionFixture(id: UUID = UUID()) -> WorkoutSessionRecord {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    return WorkoutSessionRecord(
        id: id, workoutID: "name:test workout", workoutName: "Test Workout", difficulty: "beginner",
        startedAt: start, endedAt: start.addingTimeInterval(100), activeSeconds: 60,
        activeIntervals: [DateInterval(start: start, duration: 30), DateInterval(start: start.addingTimeInterval(60), duration: 30)]
    )
}

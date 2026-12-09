import HealthKit
import XCTest
@testable import skatefit

final class WorkoutHealthExporterTests: XCTestCase {
    @MainActor
    func testPermissionSheetSuccessDoesNotMeanWritePermissionWasGranted() async throws {
        let (history, _, record) = try makeHistory()
        let access = FakeWorkoutHealthAccess()
        access.authorization = .notDetermined
        access.afterRequest = .denied
        let exporter = WorkoutHealthExporter(history: history, access: access)
        do { try await exporter.export(record.id, activity: .other); XCTFail("Denied export must fail") }
        catch { XCTAssertTrue(error is WorkoutHealthError) }
        XCTAssertEqual(access.requests, 1)
        XCTAssertTrue(access.saved.isEmpty)
        XCTAssertNil(history.sessions[0].healthExportedAt)
        XCTAssertNil(history.sessions[0].healthActivity)
        XCTAssertNil(exporter.exportingID)
    }

    @MainActor
    func testUnavailableHealthDoesNotRequestPermissionOrChangeLocalRecord() async throws {
        let (history, _, record) = try makeHistory()
        let access = FakeWorkoutHealthAccess()
        access.isAvailable = false
        let exporter = WorkoutHealthExporter(history: history, access: access)
        do { try await exporter.export(record.id, activity: .other); XCTFail("Unavailable export must fail") }
        catch { XCTAssertTrue(error is WorkoutHealthError) }
        XCTAssertEqual(access.requests, 0)
        XCTAssertTrue(access.saved.isEmpty)
        XCTAssertEqual(history.sessions, [record])
    }

    @MainActor
    func testSuccessfulExportSavesOnceAndDuplicateTapIsIdempotent() async throws {
        let (history, _, record) = try makeHistory()
        let access = FakeWorkoutHealthAccess()
        let exporter = WorkoutHealthExporter(history: history, access: access)
        try await exporter.export(record.id, activity: .flexibility)
        try await exporter.export(record.id, activity: .other)
        XCTAssertEqual(access.saved.count, 1)
        XCTAssertEqual(access.saved[0].healthActivity, .flexibility)
        XCTAssertNotNil(history.sessions[0].healthExportedAt)
        XCTAssertEqual(history.sessions[0].healthActivity, .flexibility)
    }

    @MainActor
    func testFailedHealthSaveRetainsLocalWorkoutAndRetryKeepsOriginalActivity() async throws {
        let (history, _, record) = try makeHistory()
        let access = FakeWorkoutHealthAccess()
        access.failSave = true
        let exporter = WorkoutHealthExporter(history: history, access: access)
        do { try await exporter.export(record.id, activity: .functionalStrengthTraining); XCTFail("Expected failure") }
        catch { }
        XCTAssertNil(history.sessions[0].healthExportedAt)
        XCTAssertEqual(history.sessions[0].id, record.id)
        access.failSave = false
        try await exporter.export(record.id, activity: .other)
        XCTAssertEqual(access.saved.map(\.healthActivity), [.functionalStrengthTraining, .functionalStrengthTraining])
        XCTAssertEqual(access.saved.map(\.id), [record.id, record.id])
    }

    @MainActor
    func testLocalExportPreparationFailurePreventsAnyHealthWrite() async throws {
        let (history, storage, record) = try makeHistory()
        storage.failWrites = true
        let access = FakeWorkoutHealthAccess()
        let exporter = WorkoutHealthExporter(history: history, access: access)
        do { try await exporter.export(record.id, activity: .other); XCTFail("Expected disk failure") }
        catch { }
        XCTAssertTrue(access.saved.isEmpty)
        XCTAssertNil(history.sessions[0].healthActivity)
    }

    @MainActor
    func testInterruptedLocalConfirmationRetriesWithSameHealthSyncIdentifierAndVersion() async throws {
        let (history, storage, record) = try makeHistory()
        storage.failOnWrite = 3 // initial record, export choice, then saved marker
        let access = FakeWorkoutHealthAccess()
        let exporter = WorkoutHealthExporter(history: history, access: access)
        do { try await exporter.export(record.id, activity: .other); XCTFail("Expected confirmation failure") }
        catch { XCTAssertTrue(error is WorkoutHealthError) }
        XCTAssertNil(history.sessions[0].healthExportedAt)
        try await exporter.export(record.id, activity: .other)
        XCTAssertEqual(access.saved.count, 2)
        let first = AppleWorkoutHealthAccess.metadata(for: access.saved[0])
        let second = AppleWorkoutHealthAccess.metadata(for: access.saved[1])
        XCTAssertEqual(first[HKMetadataKeySyncIdentifier] as? String, second[HKMetadataKeySyncIdentifier] as? String)
        XCTAssertEqual(first[HKMetadataKeySyncVersion] as? NSNumber, NSNumber(value: 1))
        XCTAssertEqual(second[HKMetadataKeySyncVersion] as? NSNumber, NSNumber(value: 1))
        XCTAssertNotNil(history.sessions[0].healthExportedAt)
    }

    @MainActor
    func testConcurrentExportIsRejectedWhileFirstSaveIsPending() async throws {
        let (history, _, record) = try makeHistory()
        let access = FakeWorkoutHealthAccess()
        access.suspendSave = true
        let exporter = WorkoutHealthExporter(history: history, access: access)
        let first = Task { try await exporter.export(record.id, activity: .other) }
        while access.continuation == nil { await Task.yield() }
        do { try await exporter.export(record.id, activity: .other); XCTFail("Expected in-progress rejection") }
        catch { XCTAssertTrue(error is WorkoutHealthError) }
        access.continuation?.resume()
        access.continuation = nil
        try await first.value
        XCTAssertEqual(access.saved.count, 1)
    }

    @MainActor
    func testPauseEventsExcludeAllGapsIncludingTrailingPauseAndMetadataHasNoInventedQuantities() {
        let record = sessionFixture()
        let events = AppleWorkoutHealthAccess.pauseEvents(for: record)
        XCTAssertEqual(events.map(\.type), [.pause, .resume, .pause])
        XCTAssertEqual(events.map { $0.dateInterval.start.timeIntervalSince(record.startedAt) }, [30, 60, 90])
        let metadata = AppleWorkoutHealthAccess.metadata(for: record)
        XCTAssertEqual(metadata[HKMetadataKeyWasUserEntered] as? Bool, true)
        XCTAssertEqual(metadata.count, 7)
        XCTAssertFalse(metadata.keys.contains(where: { $0.lowercased().contains("calor") || $0.lowercased().contains("energy") || $0.lowercased().contains("distance") || $0.lowercased().contains("heartrate") }))
    }

    @MainActor
    private func makeHistory() throws -> (WorkoutSessionHistory, MemorySessionStorage, WorkoutSessionRecord) {
        let storage = MemorySessionStorage()
        let history = WorkoutSessionHistory(storage: storage)
        let record = sessionFixture()
        try history.save(record)
        return (history, storage, record)
    }
}

@MainActor
private final class FakeWorkoutHealthAccess: WorkoutHealthAccess {
    var isAvailable = true
    var authorization: WorkoutHealthAuthorization = .authorized
    var afterRequest: WorkoutHealthAuthorization = .authorized
    var requests = 0
    var saved: [WorkoutSessionRecord] = []
    var failSave = false
    var suspendSave = false
    var continuation: CheckedContinuation<Void, Never>?
    func requestAuthorization() async throws { requests += 1; authorization = afterRequest }
    func save(_ session: WorkoutSessionRecord) async throws {
        saved.append(session)
        if suspendSave { await withCheckedContinuation { continuation = $0 } }
        if failSave { throw CocoaError(.fileWriteUnknown) }
    }
}

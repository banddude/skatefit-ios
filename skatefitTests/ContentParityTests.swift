import XCTest
@testable import skatefit

private final class ContentStubProtocol: URLProtocol {
    static var status = 503
    static var data = Data()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() { }
}

@MainActor
final class ContentParityTests: XCTestCase {
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func catalog(name: String = "Reviewed Workout", revision: Int? = nil) throws -> Data {
        var workout: [String: Any] = [
            "name": name,
            "exercises": [["section": "Main", "move": "Bridge", "description": "Controlled movement",
                           "json_file": "bridge.json", "video_file": "bridge", "beginner": "5 reps",
                           "intermediate": "8 reps", "advanced": "10 reps", "equipment": "none"]]
        ]
        if let revision { workout["content_revision"] = revision }
        return try JSONSerialization.data(withJSONObject: [workout])
    }

    private func stubSession(status: Int, data: Data = Data()) -> URLSession {
        ContentStubProtocol.status = status
        ContentStubProtocol.data = data
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ContentStubProtocol.self]
        let session = URLSession(configuration: configuration)
        addTeardownBlock { session.invalidateAndCancel() }
        return session
    }

    func testOfflineFirstLaunchUsesBundledInstructions() async throws {
        let directory = try temporaryDirectory()
        let bundle = directory.appendingPathComponent("bundle.json")
        try catalog(revision: 1).write(to: bundle)
        let service = GitHubContentService(cacheDirectory: directory.appendingPathComponent("cache"),
                                          session: stubSession(status: 503), bundledCatalogURL: bundle)
        let workouts = try await service.loadWorkouts()
        XCTAssertEqual(workouts.map(\.name), ["Reviewed Workout"])
        XCTAssertEqual(workouts.first?.contentRevision, 1)
    }

    func testCorruptCacheFallsBackToBundle() async throws {
        let directory = try temporaryDirectory()
        try Data("not json".utf8).write(to: directory.appendingPathComponent("workouts.json"))
        let bundle = directory.appendingPathComponent("bundle.json")
        try catalog().write(to: bundle)
        let service = GitHubContentService(cacheDirectory: directory, bundledCatalogURL: bundle)
        let workouts = try await service.loadWorkouts()
        XCTAssertEqual(workouts.count, 1)
    }

    func testReviewedBundleReplacesLegacyCacheOfflineAndRejectsNetworkDowngrade() async throws {
        let directory = try temporaryDirectory()
        let old = try catalog(name: "Old Workout")
        let cache = directory.appendingPathComponent("workouts.json")
        try old.write(to: cache)
        let bundle = directory.appendingPathComponent("bundle.json")
        try catalog(revision: 1).write(to: bundle)
        let service = GitHubContentService(cacheDirectory: directory, session: stubSession(status: 200, data: old), bundledCatalogURL: bundle)
        let first = try await service.loadWorkouts()
        XCTAssertEqual(first.first?.name, "Reviewed Workout")
        do { _ = try await service.downloadAndCacheWorkouts(); XCTFail("An older catalog must not replace reviewed content") }
        catch { }
        let after = try await service.loadWorkouts()
        XCTAssertEqual(after.first?.name, "Reviewed Workout")
        XCTAssertEqual(try Data(contentsOf: cache), old)
    }

    func testNewerValidCacheWinsOverBundle() async throws {
        let directory = try temporaryDirectory()
        try catalog(name: "Newer Workout", revision: 2).write(to: directory.appendingPathComponent("workouts.json"))
        let bundle = directory.appendingPathComponent("bundle.json")
        try catalog(revision: 1).write(to: bundle)
        let service = GitHubContentService(cacheDirectory: directory, bundledCatalogURL: bundle)
        let workouts = try await service.loadWorkouts()
        XCTAssertEqual(workouts.first?.name, "Newer Workout")
    }

    func testFailedRefreshRetainsVisibleCatalogAndDownloadedFiles() async throws {
        let directory = try temporaryDirectory()
        let original = try catalog()
        let cache = directory.appendingPathComponent("workouts.json")
        try original.write(to: cache)
        let video = directory.appendingPathComponent("videos/bridge.mp4")
        try FileManager.default.createDirectory(at: video.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("existing video".utf8).write(to: video)
        let service = GitHubContentService(cacheDirectory: directory, session: stubSession(status: 503), bundledCatalogURL: nil)
        let manager = ContentManager(service: service)
        manager.workoutContainers = try GitHubContentService.decodeCatalog(original)
        await manager.refreshContent()
        XCTAssertEqual(manager.workoutContainers.first?.name, "Reviewed Workout")
        XCTAssertNotNil(manager.initializationError)
        XCTAssertEqual(try Data(contentsOf: cache), original)
        XCTAssertTrue(FileManager.default.fileExists(atPath: video.path))
    }

    func testRejectsEmptyDuplicateAndMixedRevisionCatalogs() throws {
        XCTAssertThrowsError(try GitHubContentService.decodeCatalog(Data("[]".utf8)))
        let single = try JSONSerialization.jsonObject(with: catalog()) as! [[String: Any]]
        XCTAssertThrowsError(try GitHubContentService.decodeCatalog(JSONSerialization.data(withJSONObject: single + single)))
        let reviewed = try JSONSerialization.jsonObject(with: catalog(name: "Other", revision: 1)) as! [[String: Any]]
        XCTAssertThrowsError(try GitHubContentService.decodeCatalog(JSONSerialization.data(withJSONObject: single + reviewed)))
        var nullRevision = single
        nullRevision[0]["content_revision"] = NSNull()
        XCTAssertThrowsError(try GitHubContentService.decodeCatalog(JSONSerialization.data(withJSONObject: nullRevision)))
    }

    func testVideoFilenameTraversalAndURLsAreRejected() throws {
        for filename in ["../bridge", "/tmp/bridge.mp4", "https://example.com/a.mp4", "a%2fb.mp4", ".mp4", "a.mp4/other"] {
            XCTAssertThrowsError(try GitHubContentService.normalizedVideoFilename(filename))
        }
        XCTAssertEqual(try GitHubContentService.normalizedVideoFilename("1_foot_heel_bridges"), "1_foot_heel_bridges.mp4")
    }

    func testVideoInventoryRejectsPartialFilesAndCleanupPreservesOtherData() throws {
        let directory = try temporaryDirectory()
        let videos = directory.appendingPathComponent("videos")
        try FileManager.default.createDirectory(at: videos, withIntermediateDirectories: true)
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "replay-fixture", withExtension: "mp4"))
        let data = try Data(contentsOf: fixture)
        try data.write(to: videos.appendingPathComponent("shared.mp4"))
        try data.prefix(data.count / 2).write(to: videos.appendingPathComponent("truncated.mp4"))
        try Data("version https://git-lfs.github.com/spec/v1".utf8).write(to: videos.appendingPathComponent("pointer.mp4"))
        try Data("keep".utf8).write(to: videos.appendingPathComponent("notes.txt"))
        try Data("keep".utf8).write(to: directory.appendingPathComponent("workouts.json"))
        let outside = directory.appendingPathComponent("outside.mp4")
        try data.write(to: outside)
        try FileManager.default.createSymbolicLink(at: videos.appendingPathComponent("linked.mp4"), withDestinationURL: outside)
        let service = GitHubContentService(cacheDirectory: directory, bundledCatalogURL: nil)
        XCTAssertEqual(Set(service.videoBytes.keys), ["shared.mp4"])
        XCTAssertEqual(service.videoBytes["shared.mp4"], Int64(data.count))
        XCTAssertNil(service.cachedVideoURL(fileName: "truncated"))
        try service.clearDownloadedVideos()
        XCTAssertTrue(service.videoBytes.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: videos.appendingPathComponent("pointer.mp4").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: videos.appendingPathComponent("notes.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("workouts.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path))
    }

    func testUnexpectedVideoDirectoryIsNeverRemovedByDownloadOrRetry() async throws {
        let directory = try temporaryDirectory()
        let occupied = directory.appendingPathComponent("videos/bridge.mp4")
        try FileManager.default.createDirectory(at: occupied, withIntermediateDirectories: true)
        let preserved = occupied.appendingPathComponent("preserve.txt")
        try Data("keep".utf8).write(to: preserved)
        let service = GitHubContentService(cacheDirectory: directory, session: stubSession(status: 503), bundledCatalogURL: nil)
        do { _ = try await service.downloadVideo(fileName: "bridge"); XCTFail("Unexpected destination must be rejected") }
        catch { }
        XCTAssertThrowsError(try service.invalidateVideo(fileName: "bridge"))
        XCTAssertEqual(try Data(contentsOf: preserved), Data("keep".utf8))
    }

    func testEquipmentSearchAndExerciseCountSortMatchAndroidContract() throws {
        let workouts = try GitHubContentService.decodeCatalog(catalog())
        var workout = try XCTUnwrap(workouts.first)
        var filter = WorkoutFilter()
        filter.bodyweightOnly = true
        XCTAssertTrue(filter.matches(workout))
        workout.exercises[0].equipment = nil
        XCTAssertFalse(filter.matches(workout), "Unknown equipment is not bodyweight")
        workout.exercises[0].equipment = "Dumbbells, box or bench"
        filter.bodyweightOnly = false
        filter.availableEquipment = ["dumbbells"]
        XCTAssertFalse(filter.matches(workout))
        filter.availableEquipment.insert("box or bench")
        XCTAssertTrue(filter.matches(workout))
        filter.query = "controlled"
        XCTAssertTrue(filter.matches(workout), "Search includes exercise descriptions")
        var longer = workout
        longer.name = "Longer"
        longer.exercises += workout.exercises
        XCTAssertEqual(WorkoutSortOrder.fewestExercises.apply(to: [longer, workout]).map(\.name), [workout.name, "Longer"])
        XCTAssertEqual(WorkoutSortOrder.mostExercises.apply(to: [workout, longer]).map(\.name), ["Longer", workout.name])
    }

    func testBundledCatalogContainsSevenReviewedWorkoutsAndAllMetadata() throws {
        let bundle = try XCTUnwrap(Bundle.main.url(forResource: "workouts", withExtension: "json"))
        let workouts = try GitHubContentService.decodeCatalog(Data(contentsOf: bundle))
        XCTAssertEqual(workouts.count, 7)
        XCTAssertEqual(workouts.flatMap(\.exercises).count, 63)
        XCTAssertEqual(GitHubContentService.revision(of: workouts), 1)
        XCTAssertTrue(workouts.allSatisfy { $0.description != nil && !($0.guidance ?? []).isEmpty && !($0.safetyNotes ?? []).isEmpty })
        XCTAssertTrue(workouts.flatMap(\.exercises).allSatisfy { $0.equipmentKnown && !($0.targetMuscles ?? []).isEmpty && $0.skateboardingBenefit != nil })
    }
}

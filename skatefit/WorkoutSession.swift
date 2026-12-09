import Foundation
import Combine

/// A user-confirmed session, not a count of exercise videos watched.
struct WorkoutSessionRecord: Codable, Equatable, Identifiable {
    let id: UUID
    let workoutID: String
    let workoutName: String
    let difficulty: String
    let startedAt: Date
    let endedAt: Date
    let activeSeconds: Int
    let activeIntervals: [DateInterval]
    var healthExportedAt: Date? = nil
    var healthActivity: WorkoutHealthActivity? = nil

    var isValid: Bool {
        guard !workoutID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !workoutName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              WorkoutDifficulty(rawValue: difficulty) != nil,
              startedAt.timeIntervalSince1970.isFinite,
              endedAt.timeIntervalSince1970.isFinite,
              endedAt > startedAt,
              activeSeconds > 0,
              !activeIntervals.isEmpty else { return false }

        var previousEnd = startedAt
        var duration = 0.0
        for interval in activeIntervals {
            guard interval.start.timeIntervalSince1970.isFinite,
                  interval.end.timeIntervalSince1970.isFinite,
                  interval.duration.isFinite,
                  interval.duration > 0,
                  interval.start >= previousEnd,
                  interval.end <= endedAt else { return false }
            duration += interval.duration
            previousEnd = interval.end
        }
        return duration + 0.000_001 >= Double(activeSeconds) &&
            duration - Double(activeSeconds) < 1.000_001 &&
            Double(activeSeconds) <= endedAt.timeIntervalSince(startedAt)
    }

    /// Gaps, including any final paused period, are excluded from HealthKit duration.
    var pauseIntervals: [DateInterval] {
        var cursor = startedAt
        var result: [DateInterval] = []
        for interval in activeIntervals {
            if interval.start > cursor {
                result.append(DateInterval(start: cursor, end: interval.start))
            }
            cursor = interval.end
        }
        if endedAt > cursor { result.append(DateInterval(start: cursor, end: endedAt)) }
        return result
    }

    static func durationText(seconds: Int) -> String {
        let seconds = max(0, seconds)
        if seconds >= 3_600 {
            return String(format: "%d:%02d:%02d", seconds / 3_600, (seconds % 3_600) / 60, seconds % 60)
        }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

@MainActor
final class WorkoutSessionRecorder: ObservableObject {
    enum State { case ready, running, paused, finished, discarded }

    @Published private(set) var state: State = .ready
    let id: UUID

    private let workoutID: String
    private let workoutName: String
    private let difficulty: String
    private let wallClock: () -> Date
    private let uptime: () -> TimeInterval
    private var startedAt: Date?
    private var startedUptime: TimeInterval?
    private var runningSince: TimeInterval?
    private var activeRanges: [Range<TimeInterval>] = []
    private var finishOffset: TimeInterval?

    init(
        id: UUID = UUID(),
        workoutID: String,
        workoutName: String,
        difficulty: WorkoutDifficulty,
        wallClock: @escaping () -> Date = Date.init,
        uptime: (() -> TimeInterval)? = nil
    ) {
        self.id = id
        self.workoutID = workoutID
        self.workoutName = workoutName
        self.difficulty = difficulty.rawValue
        self.wallClock = wallClock
        self.uptime = uptime ?? Self.continuousElapsedClock()
    }

    var activeSeconds: Int {
        let completed = activeRanges.reduce(0) { $0 + $1.upperBound - $1.lowerBound }
        let current = runningSince.map { max(0, offset - $0) } ?? 0
        return Int((completed + current).rounded(.down))
    }

    func start() {
        guard state == .ready else { return }
        startedAt = wallClock()
        startedUptime = uptime()
        runningSince = 0
        state = .running
    }

    func pause() {
        guard state == .running, let runningSince else { return }
        let end = max(runningSince, offset)
        if end > runningSince { activeRanges.append(runningSince..<end) }
        self.runningSince = nil
        state = .paused
    }

    func resume() {
        guard state == .paused else { return }
        finishOffset = nil
        runningSince = offset
        state = .running
    }

    /// Freeze the proposed end before the confirmation UI is shown.
    func prepareToFinish() {
        guard state == .running || state == .paused else { return }
        pause()
        finishOffset = offset
    }

    func recordForConfirmation() throws -> WorkoutSessionRecord {
        guard state == .paused,
              let startedAt,
              let finishOffset,
              activeSeconds > 0 else { throw WorkoutSessionError.noActiveTime }
        let record = WorkoutSessionRecord(
            id: id,
            workoutID: workoutID,
            workoutName: workoutName,
            difficulty: difficulty,
            startedAt: startedAt,
            endedAt: startedAt.addingTimeInterval(finishOffset),
            activeSeconds: activeSeconds,
            activeIntervals: activeRanges.map {
                DateInterval(start: startedAt.addingTimeInterval($0.lowerBound), end: startedAt.addingTimeInterval($0.upperBound))
            }
        )
        guard record.isValid else { throw WorkoutSessionError.invalidRecord }
        return record
    }

    func markSaved() { state = .finished }

    func discard() {
        runningSince = nil
        state = .discarded
    }

    private var offset: TimeInterval {
        guard let startedUptime else { return 0 }
        // Wall-clock adjustments cannot add activity or produce negative sessions.
        return max(0, uptime() - startedUptime)
    }

    private static func continuousElapsedClock() -> () -> TimeInterval {
        // ContinuousClock advances during system sleep. Paused/background
        // intervals still do not count as activity, but later wall timestamps
        // retain the actual gap instead of shifting earlier after sleep.
        let clock = ContinuousClock()
        let origin = clock.now
        return {
            let elapsed = origin.duration(to: clock.now).components
            return Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1_000_000_000_000_000_000
        }
    }
}

enum WorkoutSessionError: LocalizedError {
    case noActiveTime
    case invalidRecord
    case unreadableHistory
    case missingRecord
    case conflictingRecord

    var errorDescription: String? {
        switch self {
        case .noActiveTime: return "Record at least one second of activity before saving a workout."
        case .invalidRecord: return "This workout could not be saved because its timing information is invalid."
        case .unreadableHistory: return "Workout history could not be read. The existing file has been kept unchanged. Try loading it again before saving."
        case .missingRecord: return "This workout is no longer in your history."
        case .conflictingRecord: return "A different workout already uses this session identifier. Your saved workout has been kept unchanged."
        }
    }
}

protocol WorkoutSessionStorage {
    func read() throws -> Data?
    func write(_ data: Data) throws
}

struct FileWorkoutSessionStorage: WorkoutSessionStorage {
    let fileURL: URL

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SkateFit", isDirectory: true)
            .appendingPathComponent("workout-history-v1.json")
    }

    func read() throws -> Data? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        return try Data(contentsOf: fileURL)
    }

    func write(_ data: Data) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
    }
}

@MainActor
final class WorkoutSessionHistory: ObservableObject {
    static let shared: WorkoutSessionHistory = {
#if DEBUG
        if WorkoutLibraryUITestSupport.isEnabled {
            let suite = (ProcessInfo.processInfo.environment["UITEST_LIBRARY_SUITE"] ?? "workout-library")
                .filter { $0.isLetter || $0.isNumber || $0 == "-" }
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent("workout-history-ui-\(suite).json")
            if ProcessInfo.processInfo.arguments.contains("-ResetWorkoutLibrary") {
                try? FileManager.default.removeItem(at: file)
            }
            return WorkoutSessionHistory(storage: FileWorkoutSessionStorage(fileURL: file))
        }
#endif
        return WorkoutSessionHistory()
    }()

    @Published private(set) var sessions: [WorkoutSessionRecord] = []
    @Published private(set) var loadError: String?
    private let storage: WorkoutSessionStorage

    private struct Snapshot: Codable {
        let version: Int
        let sessions: [WorkoutSessionRecord]
    }

    init(storage: WorkoutSessionStorage = FileWorkoutSessionStorage()) {
        self.storage = storage
        reload()
    }

    func reload() {
        do {
            guard let data = try storage.read() else {
                sessions = []
                loadError = nil
                return
            }
            let decoder = JSONDecoder()
            // Preserve fractional intervals through relaunch; ISO8601's default
            // formatter drops fractions and can make adjacent intervals overlap.
            decoder.dateDecodingStrategy = .secondsSince1970
            let snapshot = try decoder.decode(Snapshot.self, from: data)
            guard snapshot.version == 1,
                  snapshot.sessions.allSatisfy(\.isValid),
                  Set(snapshot.sessions.map(\.id)).count == snapshot.sessions.count else {
                throw WorkoutSessionError.unreadableHistory
            }
            sessions = snapshot.sessions.sorted { $0.startedAt > $1.startedAt }
            loadError = nil
        } catch {
            loadError = WorkoutSessionError.unreadableHistory.localizedDescription
        }
    }

    func save(_ session: WorkoutSessionRecord) throws {
        guard session.isValid else { throw WorkoutSessionError.invalidRecord }
        guard loadError == nil else { throw WorkoutSessionError.unreadableHistory }
        if let existing = sessions.first(where: { $0.id == session.id }) {
            var candidate = session
            candidate.healthExportedAt = existing.healthExportedAt
            candidate.healthActivity = existing.healthActivity
            guard candidate == existing else { throw WorkoutSessionError.conflictingRecord }
            return
        }
        try persist((sessions + [session]).sorted { $0.startedAt > $1.startedAt })
    }

    func markHealthExported(_ id: UUID, at date: Date = Date()) throws {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { throw WorkoutSessionError.missingRecord }
        var updated = sessions
        updated[index].healthExportedAt = date
        try persist(updated)
    }

    /// Persist the user's export choice before HealthKit is called so retries
    /// use the same immutable payload, even after an interrupted response.
    func prepareHealthExport(_ id: UUID, activity: WorkoutHealthActivity) throws -> WorkoutSessionRecord {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { throw WorkoutSessionError.missingRecord }
        if sessions[index].healthActivity != nil { return sessions[index] }
        var updated = sessions
        updated[index].healthActivity = activity
        try persist(updated)
        return updated[index]
    }

    func remove(_ id: UUID) throws {
        try persist(sessions.filter { $0.id != id })
    }

    private func persist(_ updated: [WorkoutSessionRecord]) throws {
        guard loadError == nil else { throw WorkoutSessionError.unreadableHistory }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Snapshot(version: 1, sessions: updated))
        try storage.write(data)
        sessions = updated
    }
}

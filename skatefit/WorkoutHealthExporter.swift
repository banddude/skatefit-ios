import Foundation
import Combine
import HealthKit

enum WorkoutHealthActivity: String, CaseIterable, Codable, Identifiable {
    case other
    case functionalStrengthTraining
    case flexibility

    var id: String { rawValue }
    var label: String {
        switch self {
        case .other: return "Other Workout"
        case .functionalStrengthTraining: return "Functional Strength Training"
        case .flexibility: return "Flexibility"
        }
    }

    var healthKitType: HKWorkoutActivityType {
        switch self {
        case .other: return .other
        case .functionalStrengthTraining: return .functionalStrengthTraining
        case .flexibility: return .flexibility
        }
    }
}

enum WorkoutHealthAuthorization { case notDetermined, denied, authorized }

@MainActor
protocol WorkoutHealthAccess {
    var isAvailable: Bool { get }
    var authorization: WorkoutHealthAuthorization { get }
    func requestAuthorization() async throws
    func save(_ session: WorkoutSessionRecord) async throws
}

@MainActor
final class AppleWorkoutHealthAccess: WorkoutHealthAccess {
    private lazy var store = HKHealthStore()
    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    var authorization: WorkoutHealthAuthorization {
        guard isAvailable else { return .denied }
        switch store.authorizationStatus(for: HKObjectType.workoutType()) {
        case .sharingAuthorized: return .authorized
        case .sharingDenied: return .denied
        default: return .notDetermined
        }
    }

    func requestAuthorization() async throws {
        guard isAvailable else { throw WorkoutHealthError.unavailable }
        // Only the workout is written. No health data is read, and no energy,
        // heart rate, steps, distance, or exercise-minute samples are invented.
        try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [])
    }

    func save(_ session: WorkoutSessionRecord) async throws {
        guard isAvailable else { throw WorkoutHealthError.unavailable }
        guard authorization == .authorized else { throw WorkoutHealthError.denied }
        guard session.isValid, let activity = session.healthActivity else { throw WorkoutSessionError.invalidRecord }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = activity.healthKitType
        configuration.locationType = .unknown
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: nil)
        do {
            try await builder.beginCollection(at: session.startedAt)
            try await builder.addMetadata(Self.metadata(for: session))
            let events = Self.pauseEvents(for: session)
            if !events.isEmpty { try await builder.addWorkoutEvents(events) }
            try await builder.endCollection(at: session.endedAt)
            // A nil workout with no thrown error is still success when the
            // device is locked; HealthKit documents this explicitly.
            _ = try await builder.finishWorkout()
        } catch {
            builder.discardWorkout()
            throw error
        }
    }

    static func metadata(for session: WorkoutSessionRecord) -> [String: Any] {
        [
            HKMetadataKeySyncIdentifier: "skatefit.session.\(session.id.uuidString.lowercased())",
            HKMetadataKeySyncVersion: NSNumber(value: 1),
            HKMetadataKeyWorkoutBrandName: "SkateFit",
            HKMetadataKeyWasUserEntered: true,
            "com.shaffer.skatefit.workoutID": session.workoutID,
            "com.shaffer.skatefit.workoutName": session.workoutName,
            "com.shaffer.skatefit.difficulty": session.difficulty,
        ]
    }

    static func pauseEvents(for session: WorkoutSessionRecord) -> [HKWorkoutEvent] {
        session.pauseIntervals.flatMap { interval in
            var events = [HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: interval.start, duration: 0), metadata: nil)]
            if interval.end < session.endedAt {
                events.append(HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: interval.end, duration: 0), metadata: nil))
            }
            return events
        }
    }
}

enum WorkoutHealthError: LocalizedError {
    case unavailable
    case denied
    case exportInProgress
    case localConfirmationFailed

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "Apple Health is not available on this device. Your workout remains in SkateFit history."
        case .denied:
            return "SkateFit does not have permission to save workouts to Apple Health. You can enable Workouts access for SkateFit in the Health app or Settings, then try again. Your local workout is saved."
        case .exportInProgress:
            return "Another workout is still being saved to Apple Health. Please wait for it to finish."
        case .localConfirmationFailed:
            return "Apple Health accepted this workout, but SkateFit could not save the confirmation locally. Retrying uses the same session identifier to avoid duplicates."
        }
    }
}

@MainActor
final class WorkoutHealthExporter: ObservableObject {
    @Published private(set) var exportingID: UUID?
    private let access: WorkoutHealthAccess
    private let history: WorkoutSessionHistory

    init(history: WorkoutSessionHistory, access: WorkoutHealthAccess? = nil) {
        self.history = history
        self.access = access ?? AppleWorkoutHealthAccess()
    }

    var isAvailable: Bool { access.isAvailable }

    func export(_ id: UUID, activity: WorkoutHealthActivity) async throws {
        guard exportingID == nil else { throw WorkoutHealthError.exportInProgress }
        guard let existing = history.sessions.first(where: { $0.id == id }) else { throw WorkoutSessionError.missingRecord }
        if existing.healthExportedAt != nil { return }
        guard access.isAvailable else { throw WorkoutHealthError.unavailable }
        exportingID = id
        defer { exportingID = nil }

        if access.authorization == .notDetermined { try await access.requestAuthorization() }
        // Completion of the permission sheet is not a grant of write access.
        guard access.authorization == .authorized else { throw WorkoutHealthError.denied }
        let record = try history.prepareHealthExport(id, activity: activity)
        try await access.save(record)
        do {
            try history.markHealthExported(id)
        } catch {
            throw WorkoutHealthError.localConfirmationFailed
        }
    }
}

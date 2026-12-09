import Foundation
import Combine

@MainActor
final class WorkoutDownloads: ObservableObject {
    static let shared = WorkoutDownloads()
    enum Phase: Equatable { case idle, queued, downloading, stopping, stopped, failed }
    struct Status {
        let saved: Int
        let total: Int
        let phase: Phase
        let error: String?
        var isReady: Bool { total > 0 && saved == total }
        var isActive: Bool { [.queued, .downloading, .stopping].contains(phase) }
    }

    private let service: GitHubContentService
    private var observation: AnyCancellable?
    private var queue: [WorkoutContainer] = []
    private var current: WorkoutContainer?
    private var worker: Task<Void, Never>?
    private var stopRequested = false
    private var phases: [String: Phase] = [:]
    private var errors: [String: String] = [:]
    @Published private(set) var error: String?

    init(service: GitHubContentService? = nil) {
        self.service = service ?? .shared
        observation = self.service.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }

    var savedVideoCount: Int { service.videoBytes.count }
    var savedBytes: Int64 { service.videoBytes.values.reduce(0, +) }
    var isBusy: Bool { current != nil || !queue.isEmpty || service.activeDownloadCount > 0 }
    var activeWorkouts: [WorkoutContainer] { (current.map { [$0] } ?? []) + queue }

    private func filenames(_ workout: WorkoutContainer) -> [String] {
        var seen = Set<String>()
        return workout.exercises.compactMap(\.videoFile).filter { !$0.isEmpty }.compactMap {
            try? GitHubContentService.normalizedVideoFilename($0)
        }.filter { seen.insert($0).inserted }
    }

    func status(for workout: WorkoutContainer) -> Status {
        let names = filenames(workout)
        return Status(saved: names.filter { service.videoBytes[$0] != nil }.count,
                      total: names.count, phase: phases[workout.libraryID] ?? .idle,
                      error: errors[workout.libraryID])
    }

    func download(_ workout: WorkoutContainer) {
        guard !status(for: workout).isActive, !filenames(workout).isEmpty else { return }
        objectWillChange.send()
        phases[workout.libraryID] = .queued
        errors.removeValue(forKey: workout.libraryID)
        queue.append(workout)
        guard worker == nil else { return }
        worker = Task { await processQueue() }
    }

    func stop(_ workoutID: String) {
        objectWillChange.send()
        if current?.libraryID == workoutID {
            stopRequested = true
            phases[workoutID] = .stopping
        } else {
            queue.removeAll { $0.libraryID == workoutID }
            phases[workoutID] = .stopped
        }
    }

    private func processQueue() async {
        while !queue.isEmpty {
            objectWillChange.send()
            let workout = queue.removeFirst()
            current = workout
            stopRequested = false
            phases[workout.libraryID] = .downloading
            do {
                for filename in filenames(workout) {
                    if stopRequested { break }
                    _ = try await service.downloadVideo(fileName: filename)
                }
                phases[workout.libraryID] = stopRequested ? .stopped : .idle
            } catch {
                phases[workout.libraryID] = .failed
                errors[workout.libraryID] = error.localizedDescription
            }
            objectWillChange.send()
            current = nil
        }
        worker = nil
        objectWillChange.send()
    }

    func refresh() { service.refreshVideoInventory() }

    func clearDownloadedVideos() {
        guard !isBusy else { error = ContentError.busy.localizedDescription; return }
        do {
            try service.clearDownloadedVideos()
            phases = [:]
            errors = [:]
            error = nil
            objectWillChange.send()
        } catch { self.error = error.localizedDescription }
    }
}
